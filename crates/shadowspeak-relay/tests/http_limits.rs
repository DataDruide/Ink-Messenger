use axum::{http::StatusCode, Router};
use shadowspeak_relay::{app_router, RelayState, DEFAULT_TTL_SECS};
use std::net::SocketAddr;
use tokio::net::TcpListener;

async fn start_server() -> (String, tokio::task::JoinHandle<()>) {
    let state = RelayState::new();
    let app: Router = app_router(state);

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();

    let server = tokio::spawn(async move {
        axum::serve(
            listener,
            app.into_make_service_with_connect_info::<SocketAddr>(),
        )
        .await
        .unwrap();
    });

    (format!("http://{}", addr), server)
}

#[tokio::test]
async fn create_channel_accepts_missing_body_and_uses_default_ttl() {
    let (base_url, server) = start_server().await;
    let client = reqwest::Client::new();

    let response = client
        .post(format!("{}/channels", base_url))
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::CREATED);

    let body: serde_json::Value = response.json().await.unwrap();
    assert_eq!(body["ttl_seconds"].as_u64(), Some(DEFAULT_TTL_SECS));

    server.abort();
}

#[tokio::test]
async fn create_channel_rejects_invalid_json() {
    let (base_url, server) = start_server().await;
    let client = reqwest::Client::new();

    let response = client
        .post(format!("{}/channels", base_url))
        .header("content-type", "application/json")
        .body("{ invalid json }")
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::BAD_REQUEST);

    server.abort();
}

#[tokio::test]
async fn create_channel_accepts_body_at_exact_limit() {
    let (base_url, server) = start_server().await;
    let client = reqwest::Client::new();

    let body = format!("{{\"ttl_seconds\":60,\"padding\":\"{}\"}}", "a".repeat(993));

    assert_eq!(body.len(), 1024);

    let response = client
        .post(format!("{}/channels", base_url))
        .header("content-type", "application/json")
        .body(body)
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::CREATED);

    server.abort();
}

#[tokio::test]
async fn create_channel_rejects_body_over_limit() {
    let (base_url, server) = start_server().await;
    let client = reqwest::Client::new();

    let body = format!("{{\"ttl_seconds\":60,\"padding\":\"{}\"}}", "a".repeat(994));

    assert_eq!(body.len(), 1025);

    let response = client
        .post(format!("{}/channels", base_url))
        .header("content-type", "application/json")
        .body(body)
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::PAYLOAD_TOO_LARGE);

    server.abort();
}

#[tokio::test]
async fn close_channel_rejects_oversized_body() {
    let (base_url, server) = start_server().await;
    let client = reqwest::Client::new();

    let response = client
        .post(format!("{}/channels/test-channel/close", base_url))
        .header("x-shadow-secret", "invalid-secret")
        .body("a".repeat(1025))
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::PAYLOAD_TOO_LARGE);

    server.abort();
}
