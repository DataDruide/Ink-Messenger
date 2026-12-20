use axum::Router;
use futures_util::{SinkExt, StreamExt};
use reqwest::StatusCode;
use serde_json::Value;
use std::net::SocketAddr;
use std::time::Duration;
use tokio::{net::TcpListener, time::timeout};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{
        client::IntoClientRequest, http::HeaderValue, protocol::frame::coding::CloseCode, Message,
    },
};

use shadowspeak_relay::{app_router, RelayState};

#[tokio::test]
async fn websocket_rate_limit_allows_256_and_rejects_257th_message() {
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

    for index in 0..256u16 {
        let payload = index.to_be_bytes().to_vec();

        client.send(Message::Binary(payload.clone())).await.unwrap();

        let received = timeout(Duration::from_secs(3), client.next())
            .await
            .expect("Timeout beim Empfang einer erlaubten Nachricht")
            .expect("Verbindung vorzeitig beendet")
            .expect("Fehler beim Empfang");

        match received {
            Message::Binary(data) => {
                assert_eq!(data.as_slice(), payload.as_slice());
            }
            other => panic!("Unerwartete Antwort bei Nachricht {index}: {:?}", other),
        }
    }

    client.send(Message::Binary(vec![1, 2, 3])).await.unwrap();

    let close_frame = timeout(Duration::from_secs(5), async {
        loop {
            match client.next().await {
                Some(Ok(Message::Close(Some(frame)))) => break frame,
                Some(Ok(Message::Close(None))) | None => {
                    panic!("Verbindung ohne Close-Frame beendet")
                }
                Some(Err(error)) => panic!("WebSocket-Fehler: {error}"),
                Some(Ok(_)) => continue,
            }
        }
    })
    .await
    .expect("Timeout: 257. Nachricht wurde nicht abgewiesen");

    assert_eq!(close_frame.code, CloseCode::Policy);
    assert_eq!(close_frame.reason, "rate_limit_exceeded");

    let _ = client.close(None).await;
    server.abort();
}
