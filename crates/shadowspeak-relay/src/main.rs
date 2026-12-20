use shadowspeak_relay::{app_router, RelayState};
use std::{net::SocketAddr, time::Duration};

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let trust_proxy_headers = match std::env::var("SHADOWSPEAK_RELAY_TRUST_PROXY") {
        Ok(value) if value.eq_ignore_ascii_case("true") => true,
        Ok(value) if value.eq_ignore_ascii_case("false") => false,
        Ok(_) => return Err("SHADOWSPEAK_RELAY_TRUST_PROXY must be either true or false".into()),
        Err(std::env::VarError::NotPresent) => false,
        Err(error) => return Err(error.into()),
    };
    let state = RelayState::with_trusted_proxy(trust_proxy_headers);
    state.spawn_sweeper(Duration::from_secs(5));

    let app = app_router(state);
    let bind =
        std::env::var("SHADOWSPEAK_RELAY_BIND").unwrap_or_else(|_| "127.0.0.1:8080".to_string());
    let addr: SocketAddr = bind.parse()?;
    println!("ShadowSpeak ephemeral relay listening on {addr} (RAM-only, TTL-gated)");

    let listener = tokio::net::TcpListener::bind(addr).await?;
    axum::serve(
        listener,
        app.into_make_service_with_connect_info::<SocketAddr>(),
    )
    .await?;
    Ok(())
}
