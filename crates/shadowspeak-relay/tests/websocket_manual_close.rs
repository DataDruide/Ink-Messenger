use axum::Router;
use futures_util::StreamExt;
use reqwest::StatusCode;
use serde_json::Value;
use std::{net::SocketAddr, time::Duration};
use tokio::{net::TcpListener, time::timeout};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, http::HeaderValue, Error as WsError, Message},
};

use shadowspeak_relay::{app_router, RelayState};

#[tokio::test]
async fn server_shutdown_sends_websocket_close_code_1001() {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();

    let state = RelayState::new();
    let app: Router = app_router(state.clone());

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
    let mut request = ws_url.into_client_request().unwrap();

    request
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    let (mut client, _) = connect_async(request).await.unwrap();

    let closed_channels = state.begin_shutdown().await;
    assert_eq!(closed_channels, 1);

    let message = timeout(Duration::from_secs(2), client.next())
        .await
        .expect("WebSocket wurde beim Shutdown nicht geschlossen")
        .expect("WebSocket-Verbindung wurde unerwartet beendet")
        .expect("WebSocket-Fehler beim Shutdown");

    match message {
        Message::Close(Some(frame)) => {
            assert_eq!(u16::from(frame.code), 1001);
            assert_eq!(frame.reason, "server_shutdown");
        }
        other => panic!("Erwarteter Close-Frame 1001, erhalten: {:?}", other),
    }

    let rejected = http
        .post(format!("http://{}/channels", addr))
        .send()
        .await
        .unwrap();

    assert_eq!(rejected.status(), StatusCode::SERVICE_UNAVAILABLE);

    server.abort();
}

#[tokio::test]
async fn manual_channel_close_terminates_all_clients() {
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

    let mut request_a = ws_url.clone().into_client_request().unwrap();
    request_a
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    let (mut client_a, _) = connect_async(request_a).await.unwrap();

    let mut request_b = ws_url.clone().into_client_request().unwrap();
    request_b
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    let (mut client_b, _) = connect_async(request_b).await.unwrap();

    let close_response = http
        .post(format!("http://{}/channels/{}/close", addr, channel_id))
        .header("x-shadow-secret", secret)
        .send()
        .await
        .unwrap();

    assert_eq!(
        close_response.status(),
        StatusCode::NO_CONTENT,
        "Manuelles Schließen muss HTTP 204 liefern"
    );

    println!("OK: Channel wurde manuell geschlossen.");

    for (name, client) in [("Client A", &mut client_a), ("Client B", &mut client_b)] {
        let result = timeout(Duration::from_secs(2), client.next())
            .await
            .unwrap_or_else(|_| panic!("{} wurde nicht geschlossen", name));

        match result {
            Some(Ok(Message::Close(_))) | None => {
                println!("OK: {} wurde geschlossen.", name);
            }
            other => {
                panic!("{} erhielt kein gültiges Close-Signal: {:?}", name, other);
            }
        }
    }

    let mut reconnect_request = ws_url.into_client_request().unwrap();
    reconnect_request
        .headers_mut()
        .insert("x-shadow-secret", HeaderValue::from_str(secret).unwrap());

    match connect_async(reconnect_request).await {
        Err(WsError::Http(response)) => {
            assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
            println!("OK: Neue Verbindung wurde abgewiesen.");
        }
        Ok(_) => panic!("Verbindung zu geschlossenem Channel wurde akzeptiert"),
        Err(error) => panic!("Unerwarteter Fehler: {}", error),
    }

    server.abort();
}

#[tokio::test]
async fn concurrent_manual_close_requests_are_atomic() {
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

    let close_url = format!("http://{}/channels/{}/close", addr, channel_id);

    let request_a = http
        .post(&close_url)
        .header("x-shadow-secret", secret)
        .send();

    let request_b = http
        .post(&close_url)
        .header("x-shadow-secret", secret)
        .send();

    let (response_a, response_b) = tokio::join!(request_a, request_b);

    let status_a = response_a.unwrap().status();
    let status_b = response_b.unwrap().status();

    let statuses = [status_a, status_b];

    assert_eq!(
        statuses
            .iter()
            .filter(|status| **status == StatusCode::NO_CONTENT)
            .count(),
        1,
        "Genau ein Request muss den Channel erfolgreich schließen"
    );

    assert_eq!(
        statuses
            .iter()
            .filter(|status| **status == StatusCode::UNAUTHORIZED)
            .count(),
        1,
        "Der zweite Request muss wegen des bereits entfernten Channels abgewiesen werden"
    );

    println!("OK: Gleichzeitige Schließanfragen wurden atomar verarbeitet.");

    server.abort();
}
