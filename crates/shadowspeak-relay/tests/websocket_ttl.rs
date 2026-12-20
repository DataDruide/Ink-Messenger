use axum::Router;
use futures_util::StreamExt;
use reqwest::StatusCode;
use serde_json::Value;
use std::net::SocketAddr;
use std::time::Duration;
use tokio::{net::TcpListener, time::timeout};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, http::HeaderValue, Error as WsError, Message},
};

use shadowspeak_relay::{app_router, RelayState};

#[tokio::test]
async fn expired_channel_closes_connections_and_rejects_reconnects() {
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
        .json(&serde_json::json!({ "ttl_seconds": 5 }))
        .send()
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::CREATED);

    let channel: Value = response.json().await.unwrap();
    let channel_id = channel["channel_id"].as_str().unwrap();
    let secret = channel["join_secret"].as_str().unwrap();

    assert_eq!(channel["ttl_seconds"].as_u64(), Some(5));

    let ws_url = format!("{}/ws/{}", ws_base, channel_id);
    let mut request = ws_url.clone().into_client_request().unwrap();

    request
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    let (mut client, _) = connect_async(request).await.unwrap();

    let close_result = timeout(Duration::from_secs(8), async {
        loop {
            match client.next().await {
                Some(Ok(Message::Close(_))) | None => break,
                Some(Err(_)) => break,
                Some(Ok(_)) => continue,
            }
        }
    })
    .await;

    assert!(
        close_result.is_ok(),
        "Die bestehende Verbindung wurde nach TTL-Ablauf nicht geschlossen"
    );

    let mut reconnect_request = ws_url.into_client_request().unwrap();

    reconnect_request
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    match connect_async(reconnect_request).await {
        Err(WsError::Http(response)) => {
            assert_eq!(
                response.status(),
                StatusCode::UNAUTHORIZED,
                "Abgelaufener Channel muss neue Verbindungen ablehnen"
            );
        }
        Ok(_) => panic!("Verbindung zu abgelaufenem Channel wurde akzeptiert"),
        Err(error) => panic!("Unerwarteter Verbindungsfehler: {error}"),
    }

    server.abort();
}
