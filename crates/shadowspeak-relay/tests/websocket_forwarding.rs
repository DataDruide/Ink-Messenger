use axum::Router;
use futures_util::{SinkExt, StreamExt};
use reqwest::StatusCode;
use serde_json::Value;
use std::{net::SocketAddr, time::Duration};
use tokio::{net::TcpListener, time::timeout};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, http::HeaderValue, Message},
};

use shadowspeak_relay::{app_router, RelayState};

#[tokio::test]
async fn two_clients_receive_identical_binary_message() {
    // Relay auf einem freien lokalen Port starten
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

    let base_url = format!("http://{}", addr);
    let http = reqwest::Client::new();

    // Channel erstellen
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

    // Client A verbinden
    let mut request_a = ws_url.clone().into_client_request().unwrap();
    request_a
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    let (mut client_a, _) = connect_async(request_a).await.unwrap();

    // Client B verbinden
    let mut request_b = ws_url.into_client_request().unwrap();
    request_b
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    let (mut client_b, _) = connect_async(request_b).await.unwrap();

    // Binärnachricht senden
    let payload = vec![0, 1, 2, 3, 127, 128, 200, 255];

    client_a
        .send(Message::Binary(payload.clone()))
        .await
        .unwrap();

    // Nachricht bei Client B empfangen
    let received_b = timeout(Duration::from_secs(3), client_b.next())
        .await
        .expect("Timeout: Client B hat keine Nachricht erhalten")
        .expect("Client B Verbindung beendet")
        .expect("Fehler beim Empfang bei Client B");

    match received_b {
        Message::Binary(data) => {
            assert_eq!(data.as_slice(), payload.as_slice());
        }
        other => panic!("Unerwarteter Nachrichtentyp bei Client B: {:?}", other),
    }

    // Auch Client A erhält wegen Broadcast eine Kopie
    let received_a = timeout(Duration::from_secs(3), client_a.next())
        .await
        .expect("Timeout: Client A hat keine Broadcast-Kopie erhalten")
        .expect("Client A Verbindung beendet")
        .expect("Fehler beim Empfang bei Client A");

    match received_a {
        Message::Binary(data) => {
            assert_eq!(data.as_slice(), payload.as_slice());
        }
        other => panic!("Unerwarteter Nachrichtentyp bei Client A: {:?}", other),
    }

    let _ = client_a.close(None).await;
    let _ = client_b.close(None).await;

    server.abort();
}
