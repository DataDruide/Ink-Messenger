use shadowspeak_relay::{app_router, RelayState};
use std::{net::SocketAddr, time::Duration};

#[tokio::main]
async fn main() {
    let state = RelayState::new();
    state.spawn_sweeper(Duration::from_secs(5));

    let app = app_router(state);
    let addr = SocketAddr::from(([127, 0, 0, 1], 8080));
    println!("ShadowSpeak Ephemeral Relay läuft auf ws://{addr} (RAM-only, TTL-gesteuert)");

    let listener = tokio::net::TcpListener::bind(addr).await.unwrap();
    axum::serve(listener, app).await.unwrap();
}
