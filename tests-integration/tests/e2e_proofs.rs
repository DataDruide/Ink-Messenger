use futures_util::{SinkExt, StreamExt};
use serde::{Deserialize, Serialize};
use shadowspeak_core::crypto::{decrypt_aead, encrypt_aead, rotate_key, HybridKeypair};
use shadowspeak_core::vault::{SecureVault, UnlockOutcome};
use shadowspeak_relay::{app_router, RelayState};
use std::env;
use std::fs;
use std::net::SocketAddr;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::net::TcpListener;
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, http::HeaderValue, Message},
};

#[derive(Serialize)]
struct CreateChannelReq {
    ttl_seconds: u64,
}

#[derive(Deserialize)]
struct CreateChannelResp {
    channel_id: String,
    join_secret: String,
    ttl_seconds: u64,
}

#[test]
fn e2e_hybrid_session_and_decoy_preserves_vault() {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let dir = env::temp_dir().join(format!("shadowspeak_e2e_{nanos}"));
    fs::create_dir_all(&dir).unwrap();

    let vault = SecureVault::new(&dir);
    vault.init("2468", "0000", b"session-init").unwrap();

    assert!(matches!(
        vault.unlock("2468").unwrap(),
        UnlockOutcome::UnlockedReal(_)
    ));

    let _ = HybridKeypair::generate();
    let bob = HybridKeypair::generate();
    let (msg, mut a_key) = HybridKeypair::encapsulate_to(&bob.public_bundle()).unwrap();
    let mut b_key = bob.decapsulate_from(&msg).unwrap();

    let ct = encrypt_aead(&a_key, b"ephemeral-chan", b"Geheimer E2E-Test").unwrap();
    assert_eq!(
        decrypt_aead(&b_key, b"ephemeral-chan", &ct).unwrap(),
        b"Geheimer E2E-Test"
    );

    rotate_key(&mut a_key).unwrap();
    rotate_key(&mut b_key).unwrap();
    assert_eq!(a_key.0, b_key.0);

    assert!(matches!(
        vault.unlock("0000").unwrap(),
        UnlockOutcome::DecoyTriggered
    ));

    // Decoy-Erkennung darf den Vault nicht löschen.
    assert!(vault.exists());

    // Der echte PIN muss weiterhin Zugriff auf die Daten ermöglichen.
    match vault.unlock("2468").unwrap() {
        UnlockOutcome::UnlockedReal(payload) => {
            assert_eq!(payload.as_slice(), b"session-init");
        }
        UnlockOutcome::DecoyTriggered => {
            panic!("Echter PIN wurde nach Decoy-Erkennung als Decoy behandelt.");
        }
    }

    let _ = fs::remove_dir_all(&dir);
}
#[tokio::test]
async fn e2e_live_relay_encrypted_frame_fail_closed_and_ttl_expiry() {
    let state = RelayState::new();
    let app = app_router(state.clone());

    let listener = TcpListener::bind(SocketAddr::from(([127, 0, 0, 1], 0)))
        .await
        .unwrap();
    let addr = listener.local_addr().unwrap();

    let server_handle = tokio::spawn(async move {
        axum::serve(listener, app).await.unwrap();
    });

    let http = reqwest::Client::new();
    let base_url = format!("http://{addr}");

    // 1. Kanal mit minimaler TTL (5s) im RAM anlegen
    let created: CreateChannelResp = http
        .post(format!("{base_url}/channels"))
        .json(&CreateChannelReq { ttl_seconds: 5 })
        .send()
        .await
        .unwrap()
        .error_for_status()
        .unwrap()
        .json()
        .await
        .unwrap();

    assert_eq!(created.ttl_seconds, 5);

    // 2. Channel-Close und Join bleiben secret-gebunden
    let unauth_close = http
        .post(format!("{base_url}/channels/{}/close", created.channel_id))
        .send()
        .await
        .unwrap();
    assert_eq!(unauth_close.status(), reqwest::StatusCode::UNAUTHORIZED);

    let wrong_close = http
        .post(format!("{base_url}/channels/{}/close", created.channel_id))
        .header("x-shadow-secret", "wrong-secret")
        .send()
        .await
        .unwrap();
    assert_eq!(wrong_close.status(), reqwest::StatusCode::UNAUTHORIZED);

    // 3. Fail-Closed prüfen: falsches Join-Secret wird abgewiesen
    let bad_ws_url = format!("ws://{addr}/ws/{}", created.channel_id);
    let mut bad_request = bad_ws_url.clone().into_client_request().unwrap();
    bad_request
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_static("wrong-secret"));
    bad_request.headers_mut().insert(
        "sec-websocket-protocol",
        HeaderValue::from_static("shadow-v1"),
    );
    assert!(connect_async(bad_request).await.is_err());

    // 4. Zwei WebSocket-Teilnehmer mit gültigem Secret verbinden
    let good_ws_url = format!("ws://{addr}/ws/{}", created.channel_id);
    let mut sender_request = good_ws_url.clone().into_client_request().unwrap();
    sender_request.headers_mut().insert(
        "x-shadow-secret",
        HeaderValue::from_str(&created.join_secret).unwrap(),
    );
    sender_request.headers_mut().insert(
        "sec-websocket-protocol",
        HeaderValue::from_static("shadow-v1"),
    );
    let mut receiver_request = good_ws_url.clone().into_client_request().unwrap();
    receiver_request.headers_mut().insert(
        "x-shadow-secret",
        HeaderValue::from_str(&created.join_secret).unwrap(),
    );
    receiver_request.headers_mut().insert(
        "sec-websocket-protocol",
        HeaderValue::from_static("shadow-v1"),
    );
    let (mut ws_sender, _) = connect_async(sender_request).await.unwrap();
    let (mut ws_receiver, _) = connect_async(receiver_request).await.unwrap();

    // 4. Hybrid-Schlüssel ableiten und AEAD-Frame über Relay senden
    let bob = HybridKeypair::generate();
    let (hs_msg, mut alice_key) = HybridKeypair::encapsulate_to(&bob.public_bundle()).unwrap();
    let mut bob_key = bob.decapsulate_from(&hs_msg).unwrap();

    let aad = created.channel_id.as_bytes();
    let wire_frame = encrypt_aead(&alice_key, aad, b"Live-Relay-Payload").unwrap();
    ws_sender.send(Message::Binary(wire_frame)).await.unwrap();

    let received_bytes = loop {
        match ws_receiver.next().await.unwrap().unwrap() {
            Message::Binary(b) => break b,
            _ => continue,
        }
    };

    let decrypted = decrypt_aead(&bob_key, aad, &received_bytes).unwrap();
    assert_eq!(decrypted, b"Live-Relay-Payload");

    // Key-Rotation testen und zweiten Frame senden
    rotate_key(&mut alice_key).unwrap();
    rotate_key(&mut bob_key).unwrap();
    let wire_frame_2 = encrypt_aead(&alice_key, aad, b"Rotated-Key-Frame").unwrap();
    ws_sender.send(Message::Binary(wire_frame_2)).await.unwrap();

    let received_bytes_2 = loop {
        match ws_receiver.next().await.unwrap().unwrap() {
            Message::Binary(b) => break b,
            _ => continue,
        }
    };
    assert_eq!(
        decrypt_aead(&bob_key, aad, &received_bytes_2).unwrap(),
        b"Rotated-Key-Frame"
    );

    // 5. TTL abwarten, Sweep auslösen und Fail-Closed nach Ablauf prüfen
    tokio::time::sleep(Duration::from_secs(6)).await;
    let expired = state.purge_expired().await;
    assert_eq!(expired, 1);

    assert_eq!(state.active_channel_count().await, 0);

    let mut expired_request = good_ws_url.into_client_request().unwrap();
    expired_request.headers_mut().insert(
        "x-shadow-secret",
        HeaderValue::from_str(&created.join_secret).unwrap(),
    );
    expired_request.headers_mut().insert(
        "sec-websocket-protocol",
        HeaderValue::from_static("shadow-v1"),
    );
    assert!(connect_async(expired_request).await.is_err());

    server_handle.abort();
}
