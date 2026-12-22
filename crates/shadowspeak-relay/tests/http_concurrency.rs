use axum::Router;
use reqwest::StatusCode;
use serde_json::Value;
use std::{collections::HashSet, net::SocketAddr};
use tokio::{net::TcpListener, task::JoinSet};

use shadowspeak_relay::{app_router, RelayState};

#[tokio::test]
async fn concurrent_channel_creation_requests_are_handled_independently() {
    const REQUEST_COUNT: usize = 100;
    const METRICS_TOKEN: &str = "integration-test-metrics-token-with-more-than-32-bytes";

    let state = RelayState::with_trusted_proxy(true)
        .with_metrics_token(METRICS_TOKEN.to_owned())
        .unwrap();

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

    let base_url = format!("http://{}", addr);
    let client = reqwest::Client::new();
    let mut tasks = JoinSet::new();

    for index in 0..REQUEST_COUNT {
        let client = client.clone();
        let url = format!("{}/channels", base_url);

        tasks.spawn(async move {
            let client_ip = format!("198.18.{}.{}", index / 256, (index % 256) + 1);

            client
                .post(url)
                .header("x-forwarded-for", client_ip)
                .json(&serde_json::json!({ "ttl_seconds": 60 }))
                .send()
                .await
                .unwrap()
        });
    }

    let mut channel_ids = HashSet::new();

    while let Some(result) = tasks.join_next().await {
        let response = result.unwrap();

        assert_eq!(
            response.status(),
            StatusCode::CREATED,
            "Eine parallele Channel-Erstellung wurde abgewiesen"
        );

        let body: Value = response.json().await.unwrap();
        let channel_id = body["channel_id"].as_str().expect("Channel-ID fehlt");

        assert!(
            channel_ids.insert(channel_id.to_owned()),
            "Doppelte Channel-ID: {channel_id}"
        );
    }

    assert_eq!(
        channel_ids.len(),
        REQUEST_COUNT,
        "Nicht alle parallelen Requests erzeugten einen eigenen Channel"
    );

    let metrics_response = client
        .get(format!("{}/metrics", base_url))
        .bearer_auth(METRICS_TOKEN)
        .send()
        .await
        .unwrap();

    assert_eq!(metrics_response.status(), StatusCode::OK);

    let metrics: Value = metrics_response.json().await.unwrap();

    assert_eq!(
        metrics["active_channels"].as_u64(),
        Some(REQUEST_COUNT as u64)
    );

    assert_eq!(
        metrics["channels_created"].as_u64(),
        Some(REQUEST_COUNT as u64)
    );

    println!(
        "OK: {REQUEST_COUNT} parallele HTTP-Requests erzeugten {REQUEST_COUNT} eindeutige Channels."
    );

    println!("OK: Monitoring bestätigt alle {REQUEST_COUNT} Channels.");

    server.abort();
}
