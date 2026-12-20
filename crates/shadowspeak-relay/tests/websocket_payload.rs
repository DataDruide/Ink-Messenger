use axum::Router;
use futures_util::{SinkExt, StreamExt};
use reqwest::StatusCode;
use serde_json::Value;
use std::net::SocketAddr;
use std::time::Duration;
use tokio::{net::TcpListener, time::timeout};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, http::HeaderValue, Message},
};

use shadowspeak_relay::{app_router, RelayState};

#[tokio::test]
async fn payload_limit_accepts_boundary_and_closes_oversized_message() {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();

    let app: Router = app_router(RelayState::new());

    let server = tokio::spawn(async move {
        axum::serve(
            listener,
            app.into_make_service_with_connect_info::<SocketAddr>(),
        )
        .await
        .unwrap();
    });

    let http = reqwest::Client::new();
    let base_url = format!("http://{}", addr);
    let response = http
        .post(format!("{}/channels", base_url))
        .json(&serde_json::json!({ "ttl_seconds": 60 }))
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::CREATED);

    let channel: Value = response.json().await.unwrap();
    let channel_id = channel["channel_id"].as_str().unwrap();
    let secret = channel["join_secret"].as_str().unwrap();

    let ws_url = format!("ws://{}/ws/{}", addr, channel_id);
    let mut request = ws_url.into_client_request().unwrap();

    request
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    let (mut client, _) = connect_async(request).await.unwrap();

    let allowed_payload = vec![42u8; 65_536];

    client
        .send(Message::Binary(allowed_payload.clone()))
        .await
        .unwrap();

    let received = timeout(Duration::from_secs(3), client.next())
        .await
        .expect("Timeout bei erlaubter Payload")
        .expect("Verbindung unerwartet beendet")
        .expect("Fehler beim Empfang");

    match received {
        Message::Binary(data) => {
            assert_eq!(data.len(), 65_536);
            assert_eq!(data.as_slice(), allowed_payload.as_slice());
        }
        other => panic!("Unerwartete Antwort: {:?}", other),
    }

    let oversized_payload = vec![99u8; 65_537];

    client
        .send(Message::Binary(oversized_payload))
        .await
        .unwrap();

    let close_message = timeout(Duration::from_secs(5), async {
        loop {
            match client.next().await {
                Some(Ok(Message::Close(Some(frame)))) => break Some(frame),
                Some(Ok(Message::Close(None))) | None => break None,
                Some(Err(error)) => panic!("WebSocket-Fehler: {error}"),
                Some(Ok(_)) => continue,
            }
        }
    })
    .await
    .expect("Timeout: Server hat die zu große Nachricht nicht abgewiesen");

    let close_frame = close_message.expect("Server hat keinen Close-Frame gesendet");

    assert_eq!(
        close_frame.code,
        tokio_tungstenite::tungstenite::protocol::frame::coding::CloseCode::Size,
        "Erwartet wurde Close-Code 1009"
    );

    assert_eq!(
        close_frame.reason, "message_too_big",
        "Unerwarteter Close-Grund"
    );

    let _ = client.close(None).await;
    server.abort();
}
