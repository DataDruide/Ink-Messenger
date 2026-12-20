use axum::Router;
use reqwest::StatusCode;
use serde_json::Value;
use std::net::SocketAddr;
use tokio::net::TcpListener;

use shadowspeak_relay::{app_router, RelayState};

#[tokio::test]
async fn close_requires_valid_secret_and_rate_limits_failures() {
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

    let client = reqwest::Client::new();

    let response = client
        .post(format!("http://{}/channels", addr))
        .json(&serde_json::json!({ "ttl_seconds": 60 }))
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::CREATED);

    let channel: Value = response.json().await.unwrap();
    let channel_id = channel["channel_id"].as_str().unwrap();
    let valid_secret = channel["join_secret"].as_str().unwrap();

    let close_url = format!("http://{}/channels/{}/close", addr, channel_id);

    for attempt in 0..10 {
        let response = client
            .post(&close_url)
            .header("x-shadow-secret", "invalid-secret")
            .send()
            .await
            .unwrap();

        assert_eq!(
            response.status(),
            StatusCode::UNAUTHORIZED,
            "Fehlversuch {} muss HTTP 401 liefern",
            attempt + 1
        );
    }

    let eleventh = client
        .post(&close_url)
        .header("x-shadow-secret", "invalid-secret")
        .send()
        .await
        .unwrap();

    assert_eq!(eleventh.status(), StatusCode::TOO_MANY_REQUESTS);

    let valid_close = client
        .post(&close_url)
        .header("x-shadow-secret", valid_secret)
        .send()
        .await
        .unwrap();

    assert_eq!(
        valid_close.status(),
        StatusCode::NO_CONTENT,
        "Gültiges Secret muss den Channel trotz vorheriger Fehlversuche schließen können"
    );

    server.abort();
}
