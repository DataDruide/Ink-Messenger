use axum::Router;
use reqwest::StatusCode;
use serde_json::Value;
use std::net::SocketAddr;
use tokio::{
    net::TcpListener,
    time::{sleep, Duration},
};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, http::HeaderValue, Error as WsError},
};

use shadowspeak_relay::{app_router, RelayState};

async fn rejected_status(url: String, secret: &str) -> StatusCode {
    let mut request = url.into_client_request().unwrap();

    request
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    match connect_async(request).await {
        Err(WsError::Http(response)) => response.status(),
        Ok(_) => panic!("Neunte Verbindung wurde unerwartet akzeptiert"),
        Err(error) => panic!("Unerwarteter WebSocket-Fehler: {error}"),
    }
}

#[tokio::test]
async fn websocket_connection_limit_is_enforced_and_released() {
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

    let response = http
        .post(format!("http://{}/channels", addr))
        .json(&serde_json::json!({ "ttl_seconds": 60 }))
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::CREATED);

    let channel: Value = response.json().await.unwrap();
    let channel_id = channel["channel_id"].as_str().unwrap();
    let secret = channel["join_secret"].as_str().unwrap();

    let ws_url = format!("ws://{}/ws/{}", addr, channel_id);

    let mut clients = Vec::new();

    for index in 0..8 {
        let mut request = ws_url.clone().into_client_request().unwrap();

        request
            .headers_mut()
            .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

        let (client, _) = connect_async(request).await.unwrap_or_else(|error| {
            panic!("Verbindung {} von 8 wurde abgewiesen: {}", index + 1, error)
        });

        clients.push(client);
    }

    println!("OK: Alle 8 erlaubten Verbindungen wurden akzeptiert.");

    let ninth_status = rejected_status(ws_url.clone(), secret).await;

    assert_eq!(
        ninth_status,
        StatusCode::UNAUTHORIZED,
        "Die neunte Verbindung muss abgewiesen werden"
    );

    println!("OK: Die neunte Verbindung wurde abgewiesen.");

    clients[0].close(None).await.unwrap();

    sleep(Duration::from_millis(300)).await;

    let mut request = ws_url.into_client_request().unwrap();

    request
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    let (mut replacement, _) = connect_async(request)
        .await
        .expect("Nach dem Trennen muss wieder ein Verbindungsplatz frei sein");

    println!("OK: Nach dem Trennen wurde ein neuer Verbindungsplatz freigegeben.");

    let _ = replacement.close(None).await;

    for client in clients.iter_mut().skip(1) {
        let _ = client.close(None).await;
    }

    server.abort();
}
