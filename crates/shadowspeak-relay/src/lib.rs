use axum::{
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        Path, Query, State,
    },
    http::StatusCode,
    response::IntoResponse,
    routing::{get, post},
    Json, Router,
};
use futures_util::{SinkExt, StreamExt};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc,
    },
    time::{Duration, Instant},
};
use tokio::sync::{broadcast, RwLock};
use uuid::Uuid;
use zeroize::Zeroize;

pub const DEFAULT_TTL_SECS: u64 = 900;
pub const MAX_TTL_SECS: u64 = 3600;
pub const MAX_PAYLOAD_BYTES: usize = 64 * 1024;

#[derive(Clone)]
struct EphemeralChannel {
    join_secret: String,
    expires_at: Instant,
    tx: broadcast::Sender<Vec<u8>>,
}

impl Drop for EphemeralChannel {
    fn drop(&mut self) {
        unsafe {
            self.join_secret.as_bytes_mut().zeroize();
        }
    }
}

#[derive(Default)]
struct RelayMetrics {
    channels_created: AtomicU64,
    channels_expired: AtomicU64,
    channels_closed_manual: AtomicU64,
    frames_forwarded: AtomicU64,
    rejected_requests: AtomicU64,
}

#[derive(Clone)]
pub struct RelayState {
    channels: Arc<RwLock<HashMap<String, EphemeralChannel>>>,
    metrics: Arc<RelayMetrics>,
}

impl Default for RelayState {
    fn default() -> Self {
        Self::new()
    }
}

impl RelayState {
    pub fn new() -> Self {
        Self {
            channels: Arc::new(RwLock::new(HashMap::new())),
            metrics: Arc::new(RelayMetrics::default()),
        }
    }

    pub fn spawn_sweeper(&self, interval_duration: Duration) {
        let state = self.clone();
        tokio::spawn(async move {
            let mut interval = tokio::time::interval(interval_duration);
            loop {
                interval.tick().await;
                state.purge_expired().await;
            }
        });
    }

    pub async fn purge_expired(&self) -> u64 {
        let now = Instant::now();
        let mut expired_count = 0u64;

        {
            let mut map = self.channels.write().await;
            map.retain(|_, ch| {
                let alive = now < ch.expires_at;
                if !alive {
                    expired_count += 1;
                }
                alive
            });
        }

        if expired_count > 0 {
            self.metrics
                .channels_expired
                .fetch_add(expired_count, Ordering::Relaxed);
        }

        expired_count
    }
}

#[derive(Deserialize)]
struct CreateChannelRequest {
    ttl_seconds: Option<u64>,
}

#[derive(Serialize)]
struct CreateChannelResponse {
    channel_id: String,
    join_secret: String,
    ttl_seconds: u64,
}

#[derive(Serialize, Deserialize, Debug)]
pub struct StatsResponse {
    pub active_channels: usize,
    pub channels_created: u64,
    pub channels_expired: u64,
    pub channels_closed_manual: u64,
    pub frames_forwarded: u64,
    pub rejected_requests: u64,
}

#[derive(Deserialize)]
struct WsAuthQuery {
    secret: String,
}

pub fn app_router(state: RelayState) -> Router {
    Router::new()
        .route("/channels", post(create_channel))
        .route("/channels/:id/close", post(close_channel))
        .route("/ws/:id", get(ws_handler))
        .route("/stats", get(stats_handler))
        .with_state(state)
}

async fn create_channel(
    State(state): State<RelayState>,
    payload: Option<Json<CreateChannelRequest>>,
) -> impl IntoResponse {
    let requested_ttl = payload
        .and_then(|p| p.ttl_seconds)
        .unwrap_or(DEFAULT_TTL_SECS);
    let ttl_seconds = requested_ttl.clamp(5, MAX_TTL_SECS);

    let channel_id = Uuid::new_v4().to_string();
    let join_secret = format!("{}{}", Uuid::new_v4().simple(), Uuid::new_v4().simple());
    let now = Instant::now();
    let expires_at = now + Duration::from_secs(ttl_seconds);

    let (tx, _) = broadcast::channel::<Vec<u8>>(128);

    let channel = EphemeralChannel {
        join_secret: join_secret.clone(),
        expires_at,
        tx,
    };

    {
        let mut map = state.channels.write().await;
        map.insert(channel_id.clone(), channel);
    }

    state
        .metrics
        .channels_created
        .fetch_add(1, Ordering::Relaxed);

    (
        StatusCode::CREATED,
        Json(CreateChannelResponse {
            channel_id,
            join_secret,
            ttl_seconds,
        }),
    )
}

async fn close_channel(
    State(state): State<RelayState>,
    Path(channel_id): Path<String>,
) -> impl IntoResponse {
    let removed = {
        let mut map = state.channels.write().await;
        map.remove(&channel_id)
    };

    if removed.is_some() {
        state
            .metrics
            .channels_closed_manual
            .fetch_add(1, Ordering::Relaxed);
        StatusCode::NO_CONTENT
    } else {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        StatusCode::NOT_FOUND
    }
}

async fn ws_handler(
    State(state): State<RelayState>,
    Path(channel_id): Path<String>,
    Query(query): Query<WsAuthQuery>,
    ws: WebSocketUpgrade,
) -> impl IntoResponse {
    let now = Instant::now();

    let channel_opt = {
        let mut map = state.channels.write().await;
        match map.get(&channel_id) {
            Some(ch) if now >= ch.expires_at => {
                map.remove(&channel_id);
                state.metrics.channels_expired.fetch_add(1, Ordering::Relaxed);
                None
            }
            Some(ch) if ch.join_secret == query.secret => Some(ch.clone()),
            _ => None,
        }
    };

    let Some(channel) = channel_opt else {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return StatusCode::UNAUTHORIZED.into_response();
    };

    ws.on_upgrade(move |socket| handle_socket(socket, channel, state))
}

async fn handle_socket(socket: WebSocket, channel: EphemeralChannel, state: RelayState) {
    let (mut ws_sender, mut ws_receiver) = socket.split();
    let mut rx = channel.tx.subscribe();
    let tx = channel.tx.clone();
    let expires_at = channel.expires_at;

    let mut send_task = tokio::spawn(async move {
        loop {
            let now = Instant::now();
            if now >= expires_at {
                let _ = ws_sender.close().await;
                break;
            }

            let remaining = expires_at.saturating_duration_since(now);
            tokio::select! {
                _ = tokio::time::sleep(remaining) => {
                    let _ = ws_sender.close().await;
                    break;
                }
                msg = rx.recv() => {
                    match msg {
                        Ok(bytes) => {
                            if ws_sender.send(Message::Binary(bytes)).await.is_err() {
                                break;
                            }
                        }
                        Err(_) => break,
                    }
                }
            }
        }
    });

    let metrics = state.metrics.clone();
    let mut recv_task = tokio::spawn(async move {
        while let Some(Ok(msg)) = ws_receiver.next().await {
            if Instant::now() >= expires_at {
                break;
            }

            match msg {
                Message::Binary(data) => {
                    if data.len() > MAX_PAYLOAD_BYTES {
                        metrics.rejected_requests.fetch_add(1, Ordering::Relaxed);
                        break;
                    }
                    let _ = tx.send(data);
                    metrics.frames_forwarded.fetch_add(1, Ordering::Relaxed);
                }
                Message::Close(_) => break,
                _ => {}
            }
        }
    });

    tokio::select! {
        _ = &mut send_task => {
            recv_task.abort();
        }
        _ = &mut recv_task => {
            send_task.abort();
        }
    }
}

async fn stats_handler(State(state): State<RelayState>) -> impl IntoResponse {
    let active_channels = {
        let map = state.channels.read().await;
        map.len()
    };

    Json(StatsResponse {
        active_channels,
        channels_created: state.metrics.channels_created.load(Ordering::Relaxed),
        channels_expired: state.metrics.channels_expired.load(Ordering::Relaxed),
        channels_closed_manual: state.metrics.channels_closed_manual.load(Ordering::Relaxed),
        frames_forwarded: state.metrics.frames_forwarded.load(Ordering::Relaxed),
        rejected_requests: state.metrics.rejected_requests.load(Ordering::Relaxed),
    })
}
