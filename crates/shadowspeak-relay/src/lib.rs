use axum::{
    body::Bytes,
    extract::{
        ws::{CloseFrame, Message, WebSocket, WebSocketUpgrade},
        ConnectInfo, DefaultBodyLimit, Path, State,
    },
    http::{header::RETRY_AFTER, HeaderMap, StatusCode},
    response::IntoResponse,
    routing::{get, post},
    Json, Router,
};
use futures_util::{SinkExt, StreamExt};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    net::{IpAddr, Ipv4Addr, SocketAddr},
    sync::{
        atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
        Arc,
    },
    time::{Duration, Instant},
};
use subtle::ConstantTimeEq;
use tokio::sync::{broadcast, oneshot, watch, Mutex, RwLock};
use uuid::Uuid;
use zeroize::Zeroizing;

pub const DEFAULT_TTL_SECS: u64 = 900;
pub const MAX_TTL_SECS: u64 = 3600;
pub const MAX_PAYLOAD_BYTES: usize = 64 * 1024;
pub const MAX_CHANNELS: usize = 1024;
pub const MAX_CONNECTIONS_PER_CHANNEL: usize = 8;
pub const MAX_FRAMES_PER_WINDOW: usize = 256;
pub const FRAME_WINDOW_SECS: u64 = 10;
pub const MAX_CHANNEL_CREATIONS_PER_MINUTE: usize = 10;
const MAX_TRACKED_RATE_LIMIT_IPS: usize = 4096;
const CHANNEL_CREATION_WINDOW: Duration = Duration::from_secs(60);

#[derive(Clone)]
struct EphemeralChannel {
    join_secret: Arc<Zeroizing<String>>,
    expires_at: Instant,
    tx: broadcast::Sender<Vec<u8>>,
    active_connections: Arc<std::sync::atomic::AtomicUsize>,
    close_tx: watch::Sender<bool>,
    frame_window_start: Arc<tokio::sync::Mutex<Instant>>,
    frame_window_count: Arc<std::sync::atomic::AtomicUsize>,
}

#[derive(Default)]
struct RelayMetrics {
    channels_created: AtomicU64,
    channels_expired: AtomicU64,
    channels_closed_manual: AtomicU64,
    frames_forwarded: AtomicU64,
    rejected_requests: AtomicU64,
    active_connections: AtomicUsize,
}

struct ConnectionLease {
    channel_active_connections: Arc<AtomicUsize>,
    metrics: Arc<RelayMetrics>,
}

impl Drop for ConnectionLease {
    fn drop(&mut self) {
        self.channel_active_connections
            .fetch_sub(1, Ordering::SeqCst);
        self.metrics
            .active_connections
            .fetch_sub(1, Ordering::SeqCst);
    }
}

struct CreateRateWindow {
    started_at: Instant,
    count: usize,
}

struct RateSaltState {
    salt: u64,
    rotated_at: Instant,
}

#[derive(Clone)]
pub struct RelayState {
    channels: Arc<RwLock<HashMap<String, EphemeralChannel>>>,
    metrics: Arc<RelayMetrics>,
    shutting_down: Arc<AtomicBool>,
    create_rate_limits: Arc<Mutex<HashMap<u64, CreateRateWindow>>>,
    auth_fail_limits: Arc<Mutex<HashMap<u64, CreateRateWindow>>>,
    rate_salt: Arc<Mutex<RateSaltState>>,
    trust_proxy_headers: bool,
    metrics_token: Option<Arc<Zeroizing<String>>>,
    started_at: Instant,
}

const AUTH_FAILURE_WINDOW: Duration = Duration::from_secs(60);
const MAX_AUTH_FAILURES_PER_WINDOW: usize = 10;
const RATE_SALT_ROTATION: Duration = Duration::from_secs(3600);

impl Default for RelayState {
    fn default() -> Self {
        Self::new()
    }
}

impl RelayState {
    pub fn new() -> Self {
        Self::with_trusted_proxy(false)
    }

    pub fn with_trusted_proxy(trust_proxy_headers: bool) -> Self {
        let seed = Uuid::new_v4().as_u128();
        let initial_salt = ((seed >> 64) as u64) ^ (seed as u64);
        Self {
            channels: Arc::new(RwLock::new(HashMap::new())),
            metrics: Arc::new(RelayMetrics::default()),
            shutting_down: Arc::new(AtomicBool::new(false)),
            create_rate_limits: Arc::new(Mutex::new(HashMap::new())),
            auth_fail_limits: Arc::new(Mutex::new(HashMap::new())),
            rate_salt: Arc::new(Mutex::new(RateSaltState {
                salt: initial_salt,
                rotated_at: Instant::now(),
            })),
            trust_proxy_headers,
            metrics_token: None,
            started_at: Instant::now(),
        }
    }

    pub fn with_metrics_token(mut self, token: String) -> Result<Self, &'static str> {
        if token.len() < 32 {
            return Err("SHADOWSPEAK_RELAY_METRICS_TOKEN must contain at least 32 bytes");
        }

        self.metrics_token = Some(Arc::new(Zeroizing::new(token)));
        Ok(self)
    }

    async fn bucket_key(&self, ip: IpAddr, now: Instant) -> u64 {
        use std::collections::hash_map::DefaultHasher;
        use std::hash::{Hash, Hasher};

        let salt = {
            let mut state = self.rate_salt.lock().await;
            if now.saturating_duration_since(state.rotated_at) >= RATE_SALT_ROTATION {
                let seed = Uuid::new_v4().as_u128();
                state.salt = ((seed >> 64) as u64) ^ (seed as u64);
                state.rotated_at = now;
            }
            state.salt
        };

        let mut hasher = DefaultHasher::new();
        salt.hash(&mut hasher);
        ip.hash(&mut hasher);
        hasher.finish()
    }

    async fn allow_channel_creation(&self, ip: IpAddr) -> bool {
        let now = Instant::now();
        let bucket = self.bucket_key(ip, now).await;
        let mut limits = self.create_rate_limits.lock().await;
        limits.retain(|_, window| {
            now.saturating_duration_since(window.started_at) < CHANNEL_CREATION_WINDOW
        });
        if !limits.contains_key(&bucket) && limits.len() >= MAX_TRACKED_RATE_LIMIT_IPS {
            return false;
        }

        let window = limits.entry(bucket).or_insert(CreateRateWindow {
            started_at: now,
            count: 0,
        });
        if now.saturating_duration_since(window.started_at) >= CHANNEL_CREATION_WINDOW {
            window.started_at = now;
            window.count = 0;
        }
        if window.count >= MAX_CHANNEL_CREATIONS_PER_MINUTE {
            return false;
        }
        window.count += 1;
        true
    }

    async fn record_auth_failure(&self, ip: IpAddr) -> bool {
        let now = Instant::now();
        let bucket = self.bucket_key(ip, now).await;
        let mut limits = self.auth_fail_limits.lock().await;
        limits.retain(|_, window| {
            now.saturating_duration_since(window.started_at) < AUTH_FAILURE_WINDOW
        });
        if !limits.contains_key(&bucket) && limits.len() >= MAX_TRACKED_RATE_LIMIT_IPS {
            return true;
        }

        let window = limits.entry(bucket).or_insert(CreateRateWindow {
            started_at: now,
            count: 0,
        });
        if now.saturating_duration_since(window.started_at) >= AUTH_FAILURE_WINDOW {
            window.started_at = now;
            window.count = 0;
        }
        window.count += 1;
        window.count > MAX_AUTH_FAILURES_PER_WINDOW
    }

    pub async fn active_channel_count(&self) -> usize {
        let now = Instant::now();
        self.channels
            .read()
            .await
            .values()
            .filter(|channel| channel.expires_at > now)
            .count()
    }

    pub async fn begin_shutdown(&self) -> usize {
        let mut map = self.channels.write().await;

        self.shutting_down.store(true, Ordering::Release);

        let channels: Vec<EphemeralChannel> = map.drain().map(|(_, channel)| channel).collect();

        for channel in &channels {
            let _ = channel.close_tx.send(true);
        }

        channels.len()
    }

    pub fn is_shutting_down(&self) -> bool {
        self.shutting_down.load(Ordering::Acquire)
    }

    pub fn spawn_sweeper(&self, interval_duration: Duration) -> tokio::task::JoinHandle<()> {
        let state = self.clone();
        tokio::spawn(async move {
            let mut interval = tokio::time::interval(interval_duration);
            loop {
                interval.tick().await;

                if state.is_shutting_down() {
                    break;
                }

                state.purge_expired().await;
            }
        })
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
    #[serde(serialize_with = "serialize_zeroizing_string")]
    join_secret: Zeroizing<String>,
    ttl_seconds: u64,
}

fn serialize_zeroizing_string<S>(
    value: &Zeroizing<String>,
    serializer: S,
) -> Result<S::Ok, S::Error>
where
    S: serde::Serializer,
{
    serializer.serialize_str(value.as_str())
}

#[derive(Serialize, Deserialize, Debug)]
pub struct StatsResponse {
    pub active_channels: usize,
    pub active_connections: usize,
    pub channels_created: u64,
    pub channels_expired: u64,
    pub channels_closed_manual: u64,
    pub frames_forwarded: u64,
    pub rejected_requests: u64,
    pub uptime_seconds: u64,
}

pub fn app_router(state: RelayState) -> Router {
    Router::new()
        .route("/channels", post(create_channel))
        .route("/channels/:id/close", post(close_channel))
        .route("/ws/:id", get(ws_handler))
        .route("/healthz", get(health_check))
        .route("/metrics", get(metrics_handler))
        .layer(DefaultBodyLimit::max(1024))
        .with_state(state)
}

async fn health_check() -> StatusCode {
    StatusCode::NO_CONTENT
}

async fn metrics_handler(
    State(state): State<RelayState>,
    headers: HeaderMap,
) -> axum::response::Response {
    let Some(expected_token) = state.metrics_token.as_ref() else {
        return StatusCode::NOT_FOUND.into_response();
    };

    let Some(provided_token) = headers
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.strip_prefix("Bearer "))
    else {
        return StatusCode::NOT_FOUND.into_response();
    };

    if expected_token
        .as_bytes()
        .ct_eq(provided_token.as_bytes())
        .unwrap_u8()
        != 1
    {
        return StatusCode::NOT_FOUND.into_response();
    }

    let stats = StatsResponse {
        active_channels: state.active_channel_count().await,
        active_connections: state.metrics.active_connections.load(Ordering::Relaxed),
        channels_created: state.metrics.channels_created.load(Ordering::Relaxed),
        channels_expired: state.metrics.channels_expired.load(Ordering::Relaxed),
        channels_closed_manual: state.metrics.channels_closed_manual.load(Ordering::Relaxed),
        frames_forwarded: state.metrics.frames_forwarded.load(Ordering::Relaxed),
        rejected_requests: state.metrics.rejected_requests.load(Ordering::Relaxed),
        uptime_seconds: state.started_at.elapsed().as_secs(),
    };

    Json(stats).into_response()
}

fn request_client_ip(
    headers: &HeaderMap,
    connect_info: Option<ConnectInfo<SocketAddr>>,
    trust_proxy_headers: bool,
) -> IpAddr {
    if trust_proxy_headers {
        if let Some(ip) = headers
            .get("x-forwarded-for")
            .and_then(|value| value.to_str().ok())
            .and_then(|value| value.trim().parse::<IpAddr>().ok())
        {
            return ip;
        }
    }

    connect_info
        .map(|ConnectInfo(address)| address.ip())
        .unwrap_or(IpAddr::V4(Ipv4Addr::LOCALHOST))
}

async fn create_channel(
    State(state): State<RelayState>,
    connect_info: Option<ConnectInfo<SocketAddr>>,
    headers: HeaderMap,
    body: Bytes,
) -> impl IntoResponse {
    let client_ip = request_client_ip(&headers, connect_info, state.trust_proxy_headers);
    if !state.allow_channel_creation(client_ip).await {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return (StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response();
    }

    let requested_ttl = if body.is_empty() {
        DEFAULT_TTL_SECS
    } else {
        match serde_json::from_slice::<CreateChannelRequest>(&body) {
            Ok(payload) => payload.ttl_seconds.unwrap_or(DEFAULT_TTL_SECS),
            Err(_) => {
                state
                    .metrics
                    .rejected_requests
                    .fetch_add(1, Ordering::Relaxed);
                return StatusCode::BAD_REQUEST.into_response();
            }
        }
    };
    let ttl_seconds = requested_ttl.clamp(5, MAX_TTL_SECS);

    let channel_id = Uuid::new_v4().to_string();
    let join_secret = Arc::new(Zeroizing::new(format!(
        "{}{}",
        Uuid::new_v4().simple(),
        Uuid::new_v4().simple()
    )));
    let now = Instant::now();
    let expires_at = now + Duration::from_secs(ttl_seconds);

    let (tx, _) = broadcast::channel::<Vec<u8>>(128);
    let (close_tx, _) = watch::channel(false);

    let channel = EphemeralChannel {
        join_secret: Arc::clone(&join_secret),
        expires_at,
        tx,
        active_connections: Arc::new(AtomicUsize::new(0)),
        close_tx,
        frame_window_start: Arc::new(tokio::sync::Mutex::new(now)),
        frame_window_count: Arc::new(AtomicUsize::new(0)),
    };

    if !insert_channel_if_capacity(&state, channel_id.clone(), channel).await {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return StatusCode::SERVICE_UNAVAILABLE.into_response();
    }

    state
        .metrics
        .channels_created
        .fetch_add(1, Ordering::Relaxed);

    (
        StatusCode::CREATED,
        Json(CreateChannelResponse {
            channel_id,
            join_secret: Zeroizing::new(join_secret.as_str().to_owned()),
            ttl_seconds,
        }),
    )
        .into_response()
}

async fn insert_channel_if_capacity(
    state: &RelayState,
    channel_id: String,
    channel: EphemeralChannel,
) -> bool {
    let mut map = state.channels.write().await;

    if state.shutting_down.load(Ordering::Acquire) || map.len() >= MAX_CHANNELS {
        return false;
    }

    map.insert(channel_id, channel);
    true
}

fn websocket_secret(headers: &HeaderMap) -> Option<&str> {
    headers.get("x-shadow-secret")?.to_str().ok()
}

fn secret_matches(expected: &str, provided: &str) -> bool {
    if expected.len() != provided.len() {
        return false;
    }
    expected.as_bytes().ct_eq(provided.as_bytes()).into()
}

async fn close_channel(
    State(state): State<RelayState>,
    connect_info: Option<ConnectInfo<SocketAddr>>,
    Path(channel_id): Path<String>,
    headers: HeaderMap,
    _body: Bytes,
) -> impl IntoResponse {
    let client_ip = request_client_ip(&headers, connect_info, state.trust_proxy_headers);

    let Some(provided_secret) = websocket_secret(&headers) else {
        let throttled = state.record_auth_failure(client_ip).await;
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return if throttled {
            (StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response()
        } else {
            StatusCode::UNAUTHORIZED.into_response()
        };
    };

    // Autorisierung und Entfernung erfolgen atomar unter demselben Schreib-Lock.
    let removed = {
        let mut map = state.channels.write().await;

        let authorized = map
            .get(&channel_id)
            .is_some_and(|channel| secret_matches(channel.join_secret.as_str(), provided_secret));

        if authorized {
            map.remove(&channel_id)
        } else {
            None
        }
    };

    if let Some(channel) = removed {
        let _ = channel.close_tx.send(true);
        state
            .metrics
            .channels_closed_manual
            .fetch_add(1, Ordering::Relaxed);
        StatusCode::NO_CONTENT.into_response()
    } else {
        let throttled = state.record_auth_failure(client_ip).await;
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        if throttled {
            (StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response()
        } else {
            StatusCode::UNAUTHORIZED.into_response()
        }
    }
}

async fn ws_handler(
    State(state): State<RelayState>,
    connect_info: Option<ConnectInfo<SocketAddr>>,
    Path(channel_id): Path<String>,
    headers: HeaderMap,
    ws: WebSocketUpgrade,
) -> impl IntoResponse {
    let client_ip = request_client_ip(&headers, connect_info, state.trust_proxy_headers);
    let Some(provided_secret) = websocket_secret(&headers) else {
        let throttled = state.record_auth_failure(client_ip).await;
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return if throttled {
            (StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response()
        } else {
            StatusCode::UNAUTHORIZED.into_response()
        };
    };

    let (channel_opt, auth_failed) = {
        let mut map = state.channels.write().await;
        let now = Instant::now();

        match map.get(&channel_id) {
            _ if state.shutting_down.load(Ordering::Acquire) => (None, false),
            Some(ch) if now >= ch.expires_at => {
                map.remove(&channel_id);
                state
                    .metrics
                    .channels_expired
                    .fetch_add(1, Ordering::Relaxed);
                (None, false)
            }
            Some(ch) if !secret_matches(ch.join_secret.as_str(), provided_secret) => (None, true),
            Some(ch)
                if ch.active_connections.load(Ordering::SeqCst) < MAX_CONNECTIONS_PER_CHANNEL =>
            {
                ch.active_connections.fetch_add(1, Ordering::SeqCst);
                state
                    .metrics
                    .active_connections
                    .fetch_add(1, Ordering::SeqCst);
                (Some(ch.clone()), false)
            }
            Some(_) => (None, false),
            None => (None, true),
        }
    };

    let Some(channel) = channel_opt else {
        let throttled = if auth_failed {
            state.record_auth_failure(client_ip).await
        } else {
            false
        };
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return if throttled {
            (StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response()
        } else {
            StatusCode::UNAUTHORIZED.into_response()
        };
    };

    let connection_lease = Arc::new(ConnectionLease {
        channel_active_connections: channel.active_connections.clone(),
        metrics: state.metrics.clone(),
    });
    let failed_upgrade_lease = Arc::clone(&connection_lease);

    ws.protocols(["shadow-v1"])
        .max_message_size(MAX_PAYLOAD_BYTES + 1)
        .on_failed_upgrade(move |_error| {
            drop(failed_upgrade_lease);
        })
        .on_upgrade(move |socket| handle_socket(socket, channel, state, connection_lease))
}

async fn handle_socket(
    socket: WebSocket,
    channel: EphemeralChannel,
    state: RelayState,
    _connection_lease: Arc<ConnectionLease>,
) {
    let (mut ws_sender, mut ws_receiver) = socket.split();
    let mut rx = channel.tx.subscribe();
    let tx = channel.tx.clone();
    let expires_at = channel.expires_at;
    let shutdown_flag = state.shutting_down.clone();
    let mut channel_close_rx = channel.close_tx.subscribe();
    let frame_window_start = channel.frame_window_start.clone();
    let frame_window_count = channel.frame_window_count.clone();

    let (close_tx, mut close_rx) = oneshot::channel::<CloseFrame>();
    let mut send_task = tokio::spawn(async move {
        loop {
            if *channel_close_rx.borrow() {
                let (code, reason) = if shutdown_flag.load(Ordering::Acquire) {
                    (1001, "server_shutdown")
                } else {
                    (1000, "channel_closed")
                };
                let _ = ws_sender
                    .send(Message::Close(Some(CloseFrame {
                        code,
                        reason: reason.into(),
                    })))
                    .await;
                let _ = ws_sender.close().await;
                break;
            }

            let now = Instant::now();
            if now >= expires_at {
                let _ = ws_sender.close().await;
                break;
            }

            let remaining = expires_at.saturating_duration_since(now);
            tokio::select! {
                _ = tokio::time::sleep(remaining) => {
                    let _ = ws_sender.send(Message::Close(Some(CloseFrame {
                        code: 1000,
                        reason: "ttl_expired".into(),
                    }))).await;
                    let _ = ws_sender.close().await;
                    break;
                }
                msg = rx.recv() => {
                    match msg {
                        Ok(bytes) => {
                            let send_res = tokio::time::timeout(
                                Duration::from_secs(5),
                                ws_sender.send(Message::Binary(bytes)),
                            ).await;
                            match send_res {
                                Ok(Ok(())) => {}
                                Ok(Err(_e)) => {
                                    break;
                                }
                                Err(_) => {
                                    break;
                                }
                            }
                        }
                        Err(_e) => {
                            break;
                        }
                    }
                }
                _ = channel_close_rx.changed() => {
                    if *channel_close_rx.borrow() {
                        let (code, reason) = if shutdown_flag.load(Ordering::Acquire) {
                            (1001, "server_shutdown")
                        } else {
                            (1000, "channel_closed")
                        };
                        let _ = ws_sender.send(Message::Close(Some(CloseFrame {
                            code,
                            reason: reason.into(),
                        }))).await;
                    }
                    let _ = ws_sender.close().await;
                    break;
                }
                close_frame = &mut close_rx => {
                    if let Ok(frame) = close_frame {
                        let _ = tokio::time::timeout(
                            Duration::from_secs(2),
                            ws_sender.send(Message::Close(Some(frame))),
                        ).await;
                    }
                    let _ = ws_sender.close().await;
                    break;
                }
            }
        }
    });

    let metrics = state.metrics.clone();
    let close_tx = Some(close_tx);
    let mut recv_task = tokio::spawn(async move {
        while let Some(msg_res) = ws_receiver.next().await {
            let msg = match msg_res {
                Ok(m) => m,
                Err(_e) => {
                    break;
                }
            };
            if Instant::now() >= expires_at {
                break;
            }

            match msg {
                Message::Binary(data) => {
                    if data.len() > MAX_PAYLOAD_BYTES {
                        metrics.rejected_requests.fetch_add(1, Ordering::Relaxed);
                        if let Some(tx_close) = close_tx {
                            let _ = tx_close.send(CloseFrame {
                                code: 1009,
                                reason: "message_too_big".into(),
                            });
                        }
                        break;
                    }
                    let within_window = {
                        let mut start = frame_window_start.lock().await;
                        let now = Instant::now();
                        if now.saturating_duration_since(*start)
                            >= Duration::from_secs(FRAME_WINDOW_SECS)
                        {
                            *start = now;
                            frame_window_count.store(0, Ordering::SeqCst);
                        }
                        frame_window_count.fetch_add(1, Ordering::SeqCst) < MAX_FRAMES_PER_WINDOW
                    };
                    if !within_window {
                        metrics.rejected_requests.fetch_add(1, Ordering::Relaxed);
                        if let Some(tx_close) = close_tx {
                            let _ = tx_close.send(CloseFrame {
                                code: 1008,
                                reason: "rate_limit_exceeded".into(),
                            });
                        }
                        break;
                    }
                    let _ = tx.send(data);
                    metrics.frames_forwarded.fetch_add(1, Ordering::Relaxed);
                }
                Message::Close(_) => {
                    break;
                }
                _ => {}
            }
        }
    });

    let reason = tokio::select! {
        res = &mut send_task => {
            recv_task.abort();
            format!("send_task beendet: {:?}", res)
        }
        res = &mut recv_task => {
            let close_result = tokio::time::timeout(
                Duration::from_secs(2),
                &mut send_task,
            ).await;

            if close_result.is_err() {
                send_task.abort();
            }

            format!("recv_task beendet: {:?}; send_task: {:?}", res, close_result)
        }
    };

    eprintln!("[relay] WebSocket beendet: {}", reason);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn shutdown_rejects_new_channels_and_closes_existing_channels() {
        let state = RelayState::new();
        let channel = test_channel();
        let close_rx = channel.close_tx.subscribe();

        {
            let mut map = state.channels.write().await;
            map.insert("existing".to_string(), channel);
        }

        assert_eq!(state.begin_shutdown().await, 1);
        assert!(state.is_shutting_down());
        assert!(*close_rx.borrow());

        assert!(
            !insert_channel_if_capacity(&state, "after-shutdown".to_string(), test_channel()).await
        );

        assert!(state.channels.read().await.is_empty());
    }

    #[tokio::test]
    async fn repeated_shutdown_is_safe() {
        let state = RelayState::new();

        assert_eq!(state.begin_shutdown().await, 0);
        assert_eq!(state.begin_shutdown().await, 0);
        assert!(state.is_shutting_down());
    }

    #[test]
    fn connection_lease_releases_both_connection_counters() {
        let channel_connections = Arc::new(AtomicUsize::new(1));
        let metrics = Arc::new(RelayMetrics::default());
        metrics.active_connections.store(1, Ordering::SeqCst);

        let lease = Arc::new(ConnectionLease {
            channel_active_connections: Arc::clone(&channel_connections),
            metrics: Arc::clone(&metrics),
        });

        let failed_upgrade_lease = Arc::clone(&lease);
        drop(failed_upgrade_lease);
        assert_eq!(channel_connections.load(Ordering::SeqCst), 1);
        assert_eq!(metrics.active_connections.load(Ordering::SeqCst), 1);

        drop(lease);
        assert_eq!(channel_connections.load(Ordering::SeqCst), 0);
        assert_eq!(metrics.active_connections.load(Ordering::SeqCst), 0);
    }

    #[tokio::test]
    async fn channel_creation_limit_is_enforced_per_ip() {
        let state = RelayState::new();
        let client_ip = IpAddr::V4(Ipv4Addr::LOCALHOST);

        for _ in 0..MAX_CHANNEL_CREATIONS_PER_MINUTE {
            assert!(state.allow_channel_creation(client_ip).await);
        }
        assert!(!state.allow_channel_creation(client_ip).await);
        assert!(
            state
                .allow_channel_creation(IpAddr::V4(Ipv4Addr::new(192, 0, 2, 1)))
                .await
        );
    }

    #[tokio::test]
    async fn auth_failure_limiter_throttles_per_bucket_and_isolates_ips() {
        let state = RelayState::new();
        let attacker_ip = IpAddr::V4(Ipv4Addr::new(198, 51, 100, 10));
        let other_ip = IpAddr::V4(Ipv4Addr::new(198, 51, 100, 11));

        for _ in 0..MAX_AUTH_FAILURES_PER_WINDOW {
            assert!(!state.record_auth_failure(attacker_ip).await);
        }
        assert!(state.record_auth_failure(attacker_ip).await);
        assert!(!state.record_auth_failure(other_ip).await);
    }

    #[test]
    fn forwarded_client_ip_requires_one_valid_ip_and_a_trusted_proxy() {
        let peer = ConnectInfo(SocketAddr::from(([127, 0, 0, 1], 8080)));
        let expected = IpAddr::V4(Ipv4Addr::new(203, 0, 113, 5));
        let fallback = IpAddr::V4(Ipv4Addr::LOCALHOST);

        let mut headers = HeaderMap::new();
        headers.insert("x-forwarded-for", "203.0.113.5".parse().unwrap());

        assert_eq!(request_client_ip(&headers, Some(peer), true), expected);

        assert_eq!(
            request_client_ip(
                &headers,
                Some(ConnectInfo(SocketAddr::from(([127, 0, 0, 1], 8080)))),
                false,
            ),
            fallback
        );

        headers.insert(
            "x-forwarded-for",
            "203.0.113.5, 198.51.100.10".parse().unwrap(),
        );

        assert_eq!(
            request_client_ip(
                &headers,
                Some(ConnectInfo(SocketAddr::from(([127, 0, 0, 1], 8080)))),
                true,
            ),
            fallback
        );

        headers.insert("x-forwarded-for", "not-an-ip".parse().unwrap());

        assert_eq!(
            request_client_ip(
                &headers,
                Some(ConnectInfo(SocketAddr::from(([127, 0, 0, 1], 8080)))),
                true,
            ),
            fallback
        );
    }

    #[tokio::test]
    async fn channel_creation_limiter_rejects_new_ips_at_capacity() {
        let state = RelayState::new();
        let client_ip = IpAddr::V4(Ipv4Addr::new(192, 0, 2, 200));
        let target_bucket = state.bucket_key(client_ip, Instant::now()).await;
        let now = Instant::now();

        {
            let mut limits = state.create_rate_limits.lock().await;
            let mut candidate = 0u64;
            while limits.len() < MAX_TRACKED_RATE_LIMIT_IPS {
                if candidate != target_bucket {
                    limits.insert(
                        candidate,
                        CreateRateWindow {
                            started_at: now,
                            count: 1,
                        },
                    );
                }
                candidate += 1;
            }
        }

        assert!(!state.allow_channel_creation(client_ip).await);
        assert_eq!(
            state.create_rate_limits.lock().await.len(),
            MAX_TRACKED_RATE_LIMIT_IPS
        );
    }

    #[tokio::test]
    async fn channel_creation_limiter_cleans_expired_entries() {
        let state = RelayState::new();
        let client_ip = IpAddr::V4(Ipv4Addr::new(192, 0, 2, 201));
        let target_bucket = state.bucket_key(client_ip, Instant::now()).await;
        let expired_at = Instant::now() - CHANNEL_CREATION_WINDOW - Duration::from_secs(1);

        state.create_rate_limits.lock().await.insert(
            target_bucket,
            CreateRateWindow {
                started_at: expired_at,
                count: MAX_CHANNEL_CREATIONS_PER_MINUTE,
            },
        );

        assert!(state.allow_channel_creation(client_ip).await);

        let limits = state.create_rate_limits.lock().await;
        assert_eq!(limits.len(), 1);
        assert_eq!(limits.get(&target_bucket).unwrap().count, 1);
    }

    #[tokio::test]
    async fn auth_failure_limiter_rejects_new_ips_at_capacity() {
        let state = RelayState::new();
        let client_ip = IpAddr::V4(Ipv4Addr::new(198, 51, 100, 200));
        let target_bucket = state.bucket_key(client_ip, Instant::now()).await;
        let now = Instant::now();

        {
            let mut limits = state.auth_fail_limits.lock().await;
            let mut candidate = 0u64;
            while limits.len() < MAX_TRACKED_RATE_LIMIT_IPS {
                if candidate != target_bucket {
                    limits.insert(
                        candidate,
                        CreateRateWindow {
                            started_at: now,
                            count: 1,
                        },
                    );
                }
                candidate += 1;
            }
        }

        assert!(state.record_auth_failure(client_ip).await);
        assert_eq!(
            state.auth_fail_limits.lock().await.len(),
            MAX_TRACKED_RATE_LIMIT_IPS
        );
    }

    #[tokio::test]
    async fn auth_failure_limiter_cleans_expired_entries() {
        let state = RelayState::new();
        let client_ip = IpAddr::V4(Ipv4Addr::new(198, 51, 100, 201));
        let target_bucket = state.bucket_key(client_ip, Instant::now()).await;
        let expired_at = Instant::now() - AUTH_FAILURE_WINDOW - Duration::from_secs(1);

        state.auth_fail_limits.lock().await.insert(
            target_bucket,
            CreateRateWindow {
                started_at: expired_at,
                count: MAX_AUTH_FAILURES_PER_WINDOW,
            },
        );

        assert!(!state.record_auth_failure(client_ip).await);

        let limits = state.auth_fail_limits.lock().await;
        assert_eq!(limits.len(), 1);
        assert_eq!(limits.get(&target_bucket).unwrap().count, 1);
    }

    fn test_channel() -> EphemeralChannel {
        let (tx, _) = broadcast::channel::<Vec<u8>>(128);
        let (close_tx, _) = watch::channel(false);
        let now = Instant::now();

        EphemeralChannel {
            join_secret: Arc::new(Zeroizing::new("test-secret".to_string())),
            expires_at: now + Duration::from_secs(60),
            tx,
            active_connections: Arc::new(AtomicUsize::new(0)),
            close_tx,
            frame_window_start: Arc::new(tokio::sync::Mutex::new(now)),
            frame_window_count: Arc::new(AtomicUsize::new(0)),
        }
    }

    #[tokio::test]
    async fn expired_channels_are_not_counted_before_sweeper_purges_them() {
        let state = RelayState::new();

        let mut expired_channel = test_channel();
        expired_channel.expires_at = Instant::now() - Duration::from_secs(1);

        {
            let mut map = state.channels.write().await;
            map.insert("expired".to_string(), expired_channel);
            map.insert("active".to_string(), test_channel());
        }

        assert_eq!(
            state.active_channel_count().await,
            1,
            "Ein abgelaufener Channel darf nicht als aktiv gezählt werden"
        );

        assert_eq!(
            state.metrics.channels_expired.load(Ordering::Relaxed),
            0,
            "Monitoring allein darf den Bereinigungszähler nicht verändern"
        );
    }

    #[tokio::test]
    async fn purge_expired_removes_channels_and_counts_them_exactly_once() {
        let state = RelayState::new();

        let mut expired_channel = test_channel();
        expired_channel.expires_at = Instant::now() - Duration::from_secs(1);

        {
            let mut map = state.channels.write().await;
            map.insert("expired".to_string(), expired_channel);
            map.insert("active".to_string(), test_channel());
        }

        assert_eq!(state.purge_expired().await, 1);
        assert_eq!(state.active_channel_count().await, 1);
        assert_eq!(state.metrics.channels_expired.load(Ordering::Relaxed), 1);

        assert_eq!(
            state.purge_expired().await,
            0,
            "Ein bereits entfernter Channel darf nicht erneut gezählt werden"
        );

        assert_eq!(state.metrics.channels_expired.load(Ordering::Relaxed), 1);
    }

    #[tokio::test]
    async fn concurrent_channel_insertions_never_exceed_capacity() {
        let state = RelayState::new();

        {
            let mut map = state.channels.write().await;

            for index in 0..(MAX_CHANNELS - 1) {
                map.insert(format!("existing-{index}"), test_channel());
            }
        }

        let first_state = state.clone();
        let second_state = state.clone();

        let first = tokio::spawn(async move {
            insert_channel_if_capacity(&first_state, "concurrent-first".to_string(), test_channel())
                .await
        });

        let second = tokio::spawn(async move {
            insert_channel_if_capacity(
                &second_state,
                "concurrent-second".to_string(),
                test_channel(),
            )
            .await
        });

        let first_inserted = first.await.unwrap();
        let second_inserted = second.await.unwrap();

        assert_ne!(
            first_inserted, second_inserted,
            "Genau eine Einfügung darf den letzten freien Platz erhalten"
        );

        assert_eq!(state.active_channel_count().await, MAX_CHANNELS);
    }
}
