use shadowspeak_relay::{app_router, RelayState};
use std::{net::SocketAddr, time::Duration};
use tokio::time::timeout;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let trust_proxy_headers = match std::env::var("SHADOWSPEAK_RELAY_TRUST_PROXY") {
        Ok(value) if value.eq_ignore_ascii_case("true") => true,
        Ok(value) if value.eq_ignore_ascii_case("false") => false,
        Ok(_) => return Err("SHADOWSPEAK_RELAY_TRUST_PROXY must be either true or false".into()),
        Err(std::env::VarError::NotPresent) => false,
        Err(error) => return Err(error.into()),
    };

    let metrics_token = match std::env::var("SHADOWSPEAK_RELAY_METRICS_TOKEN") {
        Ok(value) if value.is_empty() => None,
        Ok(value) => Some(value),
        Err(std::env::VarError::NotPresent) => None,
        Err(error) => return Err(error.into()),
    };

    let mut state = RelayState::with_trusted_proxy(trust_proxy_headers);

    if let Some(token) = metrics_token {
        state = state.with_metrics_token(token)?;
    }

    let mut sweeper = state.spawn_sweeper(Duration::from_secs(5));
    let app = app_router(state.clone());

    let bind =
        std::env::var("SHADOWSPEAK_RELAY_BIND").unwrap_or_else(|_| "127.0.0.1:8080".to_string());
    let addr: SocketAddr = bind.parse()?;

    let listener = tokio::net::TcpListener::bind(addr).await?;

    println!("ShadowSpeak ephemeral relay listening on {addr} (RAM-only, TTL-gated)");

    let shutdown_state = state.clone();

    let server = axum::serve(
        listener,
        app.into_make_service_with_connect_info::<SocketAddr>(),
    )
    .with_graceful_shutdown(async move {
        shutdown_signal().await;

        println!("[relay] Shutdown-Signal empfangen.");

        let closed = shutdown_state.begin_shutdown().await;

        println!("[relay] {closed} aktive Channels geschlossen.");
    });

    // Kein timeout hier – der Server läuft, bis ein Shutdown-Signal kommt.
    let server_result = server.await;

    state.begin_shutdown().await;

    match timeout(Duration::from_secs(6), &mut sweeper).await {
        Ok(Ok(())) => {
            println!("[relay] Sweeper kontrolliert beendet.");
        }
        Ok(Err(error)) => {
            eprintln!("[relay] Sweeper-Task fehlgeschlagen: {error}");
        }
        Err(_) => {
            eprintln!("[relay] Sweeper reagiert nicht; erzwinge Abbruch.");
            sweeper.abort();
            let _ = sweeper.await;
        }
    }

    match server_result {
        Ok(()) => {
            println!("[relay] Shutdown abgeschlossen.");
            Ok(())
        }
        Err(error) => {
            eprintln!("[relay] Server-Fehler: {error}");
            Err(error.into())
        }
    }
}

#[cfg(unix)]
async fn shutdown_signal() {
    use tokio::signal::unix::{signal, SignalKind};

    let mut terminate =
        signal(SignalKind::terminate()).expect("SIGTERM-Handler konnte nicht eingerichtet werden");

    tokio::select! {
        result = tokio::signal::ctrl_c() => {
            if let Err(error) = result {
                eprintln!("[relay] Ctrl+C Handler fehlgeschlagen: {error}");
            }
        }
        _ = terminate.recv() => {
            println!("[relay] SIGTERM empfangen.");
        }
    }
}

#[cfg(not(unix))]
async fn shutdown_signal() {
    if let Err(error) = tokio::signal::ctrl_c().await {
        eprintln!("[relay] Ctrl+C Handler fehlgeschlagen: {error}");
    }
}
