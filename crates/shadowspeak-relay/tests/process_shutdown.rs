#![cfg(unix)]

use reqwest::StatusCode;
use serde_json::Value;
use std::{
    net::TcpListener,
    process::{Child, Command, Output, Stdio},
    time::Duration,
};
use tokio::time::{sleep, timeout, Instant};

const METRICS_TOKEN: &str = "process-integration-test-metrics-token-with-more-than-32-bytes";

fn reserve_local_port() -> u16 {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    listener.local_addr().unwrap().port()
}

fn start_relay(port: u16) -> Child {
    Command::new(env!("CARGO_BIN_EXE_shadowspeak-relay"))
        .env("SHADOWSPEAK_RELAY_BIND", format!("127.0.0.1:{port}"))
        .env("SHADOWSPEAK_RELAY_TRUST_PROXY", "false")
        .env("SHADOWSPEAK_RELAY_METRICS_TOKEN", METRICS_TOKEN)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("Relay-Prozess konnte nicht gestartet werden")
}

async fn wait_for_health(port: u16, child: &mut Child) {
    let client = reqwest::Client::new();
    let url = format!("http://127.0.0.1:{port}/healthz");
    let deadline = Instant::now() + Duration::from_secs(10);

    loop {
        if let Some(status) = child.try_wait().unwrap() {
            panic!("Relay wurde vorzeitig beendet: {status}");
        }

        if let Ok(Ok(response)) = timeout(Duration::from_millis(500), client.get(&url).send()).await
        {
            if response.status() == StatusCode::NO_CONTENT {
                return;
            }
        }

        assert!(
            Instant::now() < deadline,
            "Relay wurde innerhalb von 10 Sekunden nicht erreichbar"
        );

        sleep(Duration::from_millis(50)).await;
    }
}

async fn stop_with_sigterm(mut child: Child) -> Output {
    let pid = child.id().to_string();

    let result = Command::new("kill")
        .args(["-TERM", &pid])
        .status()
        .expect("SIGTERM konnte nicht gesendet werden");

    assert!(result.success(), "kill -TERM ist fehlgeschlagen");

    let exit_status = timeout(Duration::from_secs(20), async {
        loop {
            if let Some(status) = child.try_wait().unwrap() {
                break status;
            }

            sleep(Duration::from_millis(50)).await;
        }
    })
    .await
    .unwrap_or_else(|_| {
        let _ = child.kill();
        panic!("Relay-Prozess reagierte nicht innerhalb von 20 Sekunden auf SIGTERM");
    });

    let mut output = child.wait_with_output().unwrap();
    output.status = exit_status;
    output
}

async fn read_metrics(port: u16) -> Value {
    let response = reqwest::Client::new()
        .get(format!("http://127.0.0.1:{port}/metrics"))
        .bearer_auth(METRICS_TOKEN)
        .send()
        .await
        .expect("Metrics-Anfrage fehlgeschlagen");

    assert_eq!(response.status(), StatusCode::OK);

    response.json().await.unwrap()
}

#[tokio::test]
async fn sigterm_shutdown_and_restart_start_with_empty_ram_state() {
    let port = reserve_local_port();
    let base_url = format!("http://127.0.0.1:{port}");

    let mut first_process = start_relay(port);
    wait_for_health(port, &mut first_process).await;

    let create_response = reqwest::Client::new()
        .post(format!("{base_url}/channels"))
        .json(&serde_json::json!({ "ttl_seconds": 300 }))
        .send()
        .await
        .unwrap();

    assert_eq!(create_response.status(), StatusCode::CREATED);

    let channel: Value = create_response.json().await.unwrap();

    assert!(channel["channel_id"].as_str().is_some());
    assert_eq!(
        read_metrics(port).await["active_channels"].as_u64(),
        Some(1)
    );

    println!("OK: Erster Relay-Prozess läuft und hält einen aktiven Channel.");

    let first_output = stop_with_sigterm(first_process).await;

    assert!(
        first_output.status.success(),
        "Relay wurde nicht erfolgreich beendet: {:?}",
        first_output.status
    );

    let stdout = String::from_utf8_lossy(&first_output.stdout);
    let stderr = String::from_utf8_lossy(&first_output.stderr);
    let logs = format!("{stdout}\n{stderr}");

    assert!(
        logs.contains("SIGTERM empfangen"),
        "SIGTERM wurde im Prozess nicht protokolliert: {logs}"
    );

    assert!(
        logs.contains("Sweeper kontrolliert beendet"),
        "Sweeper wurde nicht kontrolliert beendet: {logs}"
    );

    assert!(
        logs.contains("Shutdown abgeschlossen"),
        "Abschlussmeldung des Shutdowns fehlt: {logs}"
    );

    println!("OK: Echtes SIGTERM führte zum kontrollierten Prozess-Shutdown.");

    let mut second_process = start_relay(port);
    wait_for_health(port, &mut second_process).await;

    let metrics = read_metrics(port).await;

    assert_eq!(
        metrics["active_channels"].as_u64(),
        Some(0),
        "Nach dem Neustart wurden alte RAM-Channels gefunden"
    );

    assert_eq!(
        metrics["active_connections"].as_u64(),
        Some(0),
        "Nach dem Neustart wurden alte Verbindungen gefunden"
    );

    println!("OK: Neustart auf demselben Port; RAM-Zustand ist vollständig leer.");

    let second_output = stop_with_sigterm(second_process).await;

    assert!(
        second_output.status.success(),
        "Zweiter Relay-Prozess wurde nicht erfolgreich beendet"
    );

    println!("OK: Auch der zweite Prozess wurde kontrolliert beendet.");
}
