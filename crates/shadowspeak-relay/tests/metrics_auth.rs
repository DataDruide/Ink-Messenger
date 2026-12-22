use axum::{http::StatusCode, Router};
use shadowspeak_relay::{app_router, RelayState};
use std::net::SocketAddr;
use tokio::net::TcpListener;

const METRICS_TOKEN: &str = "test-metrics-token-0123456789-abcdef";

async fn start_server(token: Option<&str>) -> (String, tokio::task::JoinHandle<()>) {
    let mut state = RelayState::new();

    if let Some(token) = token {
        state = state.with_metrics_token(token.to_owned()).unwrap();
    }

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
async fn metrics_are_hidden_when_no_token_is_configured() {
    let (base, server) = start_server(None).await;

    let response = reqwest::get(format!("{base}/metrics")).await.unwrap();

    assert_eq!(response.status(), StatusCode::NOT_FOUND);
    server.abort();
}

#[tokio::test]
async fn metrics_require_the_correct_bearer_token() {
    let (base, server) = start_server(Some(METRICS_TOKEN)).await;
    let client = reqwest::Client::new();

    let missing = client.get(format!("{base}/metrics")).send().await.unwrap();
    assert_eq!(missing.status(), StatusCode::NOT_FOUND);

    let wrong = client
        .get(format!("{base}/metrics"))
        .bearer_auth("wrong-token")
        .send()
        .await
        .unwrap();
    assert_eq!(wrong.status(), StatusCode::NOT_FOUND);

    let valid = client
        .get(format!("{base}/metrics"))
        .bearer_auth(METRICS_TOKEN)
        .send()
        .await
        .unwrap();

    assert_eq!(valid.status(), StatusCode::OK);

    let stats: serde_json::Value = valid.json().await.unwrap();

    for field in [
        "active_channels",
        "active_connections",
        "channels_created",
        "channels_expired",
        "channels_closed_manual",
        "frames_forwarded",
        "rejected_requests",
        "uptime_seconds",
    ] {
        assert!(stats.get(field).is_some(), "Feld fehlt: {field}");
    }

    server.abort();
}

#[tokio::test]
async fn metrics_token_must_be_at_least_32_bytes() {
    assert!(RelayState::new()
        .with_metrics_token("too-short".to_owned())
        .is_err());
}

#[tokio::test]
async fn health_endpoint_remains_public() {
    let (base, server) = start_server(None).await;

    let response = reqwest::get(format!("{base}/healthz")).await.unwrap();

    assert_eq!(response.status(), StatusCode::NO_CONTENT);
    server.abort();
}
