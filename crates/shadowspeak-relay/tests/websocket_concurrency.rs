use axum::Router;
use futures_util::SinkExt;
use reqwest::StatusCode;
use serde_json::Value;
use std::{net::SocketAddr, time::Duration};
use tokio::{
    net::TcpListener,
    sync::{mpsc, oneshot},
    task::JoinSet,
    time::{sleep, timeout, Instant},
};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, Message},
};

use shadowspeak_relay::{app_router, RelayState};

#[tokio::test]
async fn concurrent_websocket_connections_are_tracked_and_released() {
    const CHANNEL_COUNT: usize = 10;
    const CLIENTS_PER_CHANNEL: usize = 8;
    const EXPECTED_CONNECTIONS: usize = CHANNEL_COUNT * CLIENTS_PER_CHANNEL;
    const METRICS_TOKEN: &str = "integration-test-metrics-token-with-more-than-32-bytes";

    let state = RelayState::new()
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
    let ws_base_url = format!("ws://{}", addr);
    let client = reqwest::Client::new();

    let mut channels = Vec::new();

    for _ in 0..CHANNEL_COUNT {
        let response = client
            .post(format!("{}/channels", base_url))
            .json(&serde_json::json!({ "ttl_seconds": 60 }))
            .send()
            .await
            .unwrap();

        assert_eq!(response.status(), StatusCode::CREATED);

        let body: Value = response.json().await.unwrap();

        channels.push((
            body["channel_id"].as_str().unwrap().to_owned(),
            body["join_secret"].as_str().unwrap().to_owned(),
        ));
    }

    let (connected_tx, mut connected_rx) = mpsc::unbounded_channel::<()>();
    let mut release_senders = Vec::new();
    let mut tasks = JoinSet::new();

    for (channel_id, secret) in &channels {
        for _ in 0..CLIENTS_PER_CHANNEL {
            let url = format!("{}/ws/{}", ws_base_url, channel_id);
            let secret = secret.clone();
            let connected_tx = connected_tx.clone();
            let (release_tx, release_rx) = oneshot::channel::<()>();

            release_senders.push(release_tx);

            tasks.spawn(async move {
                let mut request = url.into_client_request().unwrap();
                request
                    .headers_mut()
                    .insert("x-shadow-secret", secret.parse().unwrap());

                let (mut socket, _) = connect_async(request).await.unwrap();

                connected_tx.send(()).unwrap();

                let _ = release_rx.await;
                let _ = socket.send(Message::Close(None)).await;
            });
        }
    }

    drop(connected_tx);

    timeout(Duration::from_secs(15), async {
        for _ in 0..EXPECTED_CONNECTIONS {
            connected_rx
                .recv()
                .await
                .expect("WebSocket-Verbindung fehlgeschlagen");
        }
    })
    .await
    .expect("Nicht alle 80 WebSocket-Verbindungen wurden aufgebaut");

    let metrics_url = format!("{}/metrics", base_url);

    let metrics_response = client
        .get(&metrics_url)
        .bearer_auth(METRICS_TOKEN)
        .send()
        .await
        .unwrap();

    assert_eq!(metrics_response.status(), StatusCode::OK);

    let metrics: Value = metrics_response.json().await.unwrap();

    assert_eq!(
        metrics["active_connections"].as_u64(),
        Some(EXPECTED_CONNECTIONS as u64),
        "Monitoring meldet nicht alle aktiven WebSocket-Verbindungen"
    );

    println!(
        "OK: {EXPECTED_CONNECTIONS} gleichzeitige WebSocket-Verbindungen über {CHANNEL_COUNT} Channels."
    );

    drop(release_senders);

    let release_deadline = Instant::now() + Duration::from_secs(10);

    loop {
        while let Some(result) = tasks.try_join_next() {
            result.unwrap();
        }

        let response = client
            .get(&metrics_url)
            .bearer_auth(METRICS_TOKEN)
            .send()
            .await
            .unwrap();

        let metrics: Value = response.json().await.unwrap();

        if metrics["active_connections"].as_u64() == Some(0) {
            break;
        }

        assert!(
            Instant::now() < release_deadline,
            "Aktive Verbindungen wurden nach dem Schließen nicht vollständig freigegeben: {}",
            metrics["active_connections"]
        );

        sleep(Duration::from_millis(50)).await;
    }

    while let Some(result) = tasks.join_next().await {
        result.unwrap();
    }

    println!("OK: Monitoring bestätigt 0 aktive Verbindungen nach dem Schließen.");

    server.abort();
}
