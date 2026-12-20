use axum::Router;
use reqwest::StatusCode;
use serde_json::Value;
use std::net::SocketAddr;
use tokio::net::TcpListener;
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, http::HeaderValue, Error as WsError},
};

use shadowspeak_relay::{app_router, RelayState};

async fn rejected_status(url: String, secret: Option<&str>) -> StatusCode {
    let mut request = url.into_client_request().unwrap();

    if let Some(secret) = secret {
        request
            .headers_mut()
            .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());
    }

    match connect_async(request).await {
        Err(WsError::Http(response)) => response.status(),
        Ok(_) => panic!("Verbindung wurde unerwartet akzeptiert"),
        Err(error) => panic!("Unerwarteter WebSocket-Fehler: {error}"),
    }
}

#[tokio::test]
async fn websocket_rejects_invalid_authentication() {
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
    let ws_base = format!("ws://{}", addr);
    let http = reqwest::Client::new();

    let response = http
        .post(format!("{}/channels", base_url))
        .json(&serde_json::json!({ "ttl_seconds": 60 }))
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::CREATED);

    let channel: Value = response.json().await.unwrap();
    let channel_id = channel["channel_id"].as_str().unwrap();
    let valid_secret = channel["join_secret"].as_str().unwrap();

    let valid_url = format!("{}/ws/{}", ws_base, channel_id);

    let missing_secret = rejected_status(valid_url.clone(), None).await;

    assert_eq!(
        missing_secret,
        StatusCode::UNAUTHORIZED,
        "Verbindung ohne Secret muss abgewiesen werden"
    );

    let wrong_secret = rejected_status(valid_url, Some("this-is-an-invalid-secret")).await;

    assert_eq!(
        wrong_secret,
        StatusCode::UNAUTHORIZED,
        "Verbindung mit falschem Secret muss abgewiesen werden"
    );

    let unknown_channel = rejected_status(
        format!("{}/ws/{}", ws_base, "channel-does-not-exist"),
        Some(valid_secret),
    )
    .await;

    assert_eq!(
        unknown_channel,
        StatusCode::UNAUTHORIZED,
        "Unbekannte Channel-ID muss abgewiesen werden"
    );

    server.abort();
}

#[tokio::test]
async fn successful_authentication_does_not_increment_failure_limit() {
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
    let valid_secret = channel["join_secret"].as_str().unwrap();
    let ws_url = format!("ws://{}/ws/{}", addr, channel_id);

    for attempt in 0..10 {
        let status = rejected_status(ws_url.clone(), Some("incorrect-secret")).await;

        assert_eq!(
            status,
            StatusCode::UNAUTHORIZED,
            "Fehlversuch {} muss zunächst 401 liefern",
            attempt + 1
        );
    }

    let mut valid_request = ws_url.clone().into_client_request().unwrap();

    valid_request.headers_mut().insert(
        "x-shadow-secret",
        HeaderValue::from_str(valid_secret).unwrap(),
    );

    valid_request.headers_mut().insert(
        "sec-websocket-protocol",
        HeaderValue::from_static("shadow-v1"),
    );

    let (socket, response) = connect_async(valid_request)
        .await
        .expect("Gültige Authentifizierung muss trotz zehn Fehlversuchen funktionieren");

    assert_eq!(response.status(), StatusCode::SWITCHING_PROTOCOLS);
    drop(socket);

    let eleventh_failure = rejected_status(ws_url, Some("incorrect-secret")).await;

    assert_eq!(
        eleventh_failure,
        StatusCode::TOO_MANY_REQUESTS,
        "Der elfte tatsächliche Fehlversuch muss gedrosselt werden"
    );

    server.abort();
}

#[tokio::test]
async fn websocket_rejects_secret_embedded_in_subprotocol() {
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
    let valid_secret = channel["join_secret"].as_str().unwrap();
    let ws_url = format!("ws://{}/ws/{}", addr, channel_id);

    let mut request = ws_url.into_client_request().unwrap();
    request.headers_mut().insert(
        "sec-websocket-protocol",
        HeaderValue::from_str(&format!("shadow-v1-{}", valid_secret)).unwrap(),
    );

    match connect_async(request).await {
        Err(WsError::Http(response)) => {
            assert_eq!(
                response.status(),
                StatusCode::UNAUTHORIZED,
                "Ein Secret im Subprotocol darf nicht authentifizieren"
            );
        }
        Ok(_) => panic!("Legacy-Authentifizierung über Subprotocol wurde akzeptiert"),
        Err(error) => panic!("Unerwarteter WebSocket-Fehler: {error}"),
    }

    server.abort();
}
