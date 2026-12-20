use axum::{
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
        atomic::{AtomicU64, AtomicUsize, Ordering},
        Arc,
    },
    time::{Duration, Instant},
};
use subtle::ConstantTimeEq;
use tokio::sync::{broadcast, oneshot, Mutex, RwLock};
use uuid::Uuid;
use zeroize::Zeroize;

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
    join_secret: String,
    expires_at: Instant,
    tx: broadcast::Sender<Vec<u8>>,
    active_connections: Arc<std::sync::atomic::AtomicUsize>,
    frame_window_start: Arc<tokio::sync::Mutex<Instant>>,
    frame_window_count: Arc<std::sync::atomic::AtomicUsize>,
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
    create_rate_limits: Arc<Mutex<HashMap<u64, CreateRateWindow>>>,
    auth_fail_limits: Arc<Mutex<HashMap<u64, CreateRateWindow>>>,
    rate_salt: Arc<Mutex<RateSaltState>>,
    trust_proxy_headers: bool,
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
            create_rate_limits: Arc::new(Mutex::new(HashMap::new())),
            auth_fail_limits: Arc::new(Mutex::new(HashMap::new())),
            rate_salt: Arc::new(Mutex::new(RateSaltState {
                salt: initial_salt,
                rotated_at: Instant::now(),
            })),
            trust_proxy_headers,
        }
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
        self.channels.read().await.len()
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

pub fn app_router(state: RelayState) -> Router {
    Router::new()
        .route("/channels", post(create_channel))
        .route("/channels/:id/close", post(close_channel))
        .route("/ws/:id", get(ws_handler))
        .route("/healthz", get(health_check))
        .layer(DefaultBodyLimit::max(1024))
        .with_state(state)
}

async fn health_check() -> StatusCode {
    StatusCode::NO_CONTENT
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
            .and_then(|value| value.split(',').next())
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
    payload: Option<Json<CreateChannelRequest>>,
) -> impl IntoResponse {
    let client_ip = request_client_ip(&headers, connect_info, state.trust_proxy_headers);
    if !state.allow_channel_creation(client_ip).await {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return (StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response();
    }

    let requested_ttl = payload
        .and_then(|p| p.ttl_seconds)
        .unwrap_or(DEFAULT_TTL_SECS);
    let ttl_seconds = requested_ttl.clamp(5, MAX_TTL_SECS);

    {
        let map = state.channels.read().await;
        if map.len() >= MAX_CHANNELS {
            state
                .metrics
                .rejected_requests
                .fetch_add(1, Ordering::Relaxed);
            return StatusCode::SERVICE_UNAVAILABLE.into_response();
        }
    }

    let channel_id = Uuid::new_v4().to_string();
    let join_secret = format!("{}{}", Uuid::new_v4().simple(), Uuid::new_v4().simple());
    let now = Instant::now();
    let expires_at = now + Duration::from_secs(ttl_seconds);

    let (tx, _) = broadcast::channel::<Vec<u8>>(128);

    let channel = EphemeralChannel {
        join_secret: join_secret.clone(),
        expires_at,
        tx,
        active_connections: Arc::new(AtomicUsize::new(0)),
        frame_window_start: Arc::new(tokio::sync::Mutex::new(now)),
        frame_window_count: Arc::new(AtomicUsize::new(0)),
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
        .into_response()
}

fn websocket_secret(headers: &HeaderMap) -> Option<&str> {
    if let Some(value) = headers.get("x-shadow-secret") {
        return value.to_str().ok();
    }
    let value = headers.get("sec-websocket-protocol")?.to_str().ok()?;
    value
        .split(',')
        .map(str::trim)
        .find_map(|protocol| protocol.strip_prefix("shadow-v1-"))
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
) -> impl IntoResponse {
    let Some(provided_secret) = websocket_secret(&headers) else {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return StatusCode::UNAUTHORIZED.into_response();
    };
    let client_ip = request_client_ip(&headers, connect_info, state.trust_proxy_headers);
    if state.record_auth_failure(client_ip).await {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return (StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response();
    }

    let authorized = {
        let map = state.channels.read().await;
        map.get(&channel_id)
            .is_some_and(|channel| secret_matches(&channel.join_secret, provided_secret))
    };
    if !authorized {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return StatusCode::UNAUTHORIZED.into_response();
    }
    let removed = {
        let mut map = state.channels.write().await;
        map.remove(&channel_id)
    };

    if removed.is_some() {
        state
            .metrics
            .channels_closed_manual
            .fetch_add(1, Ordering::Relaxed);
        StatusCode::NO_CONTENT.into_response()
    } else {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        StatusCode::NOT_FOUND.into_response()
    }
}

async fn ws_handler(
    State(state): State<RelayState>,
    connect_info: Option<ConnectInfo<SocketAddr>>,
    Path(channel_id): Path<String>,
    headers: HeaderMap,
    ws: WebSocketUpgrade,
) -> impl IntoResponse {
    let now = Instant::now();
    let Some(provided_secret) = websocket_secret(&headers) else {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return StatusCode::UNAUTHORIZED.into_response();
    };
    let client_ip = request_client_ip(&headers, connect_info, state.trust_proxy_headers);
    if state.record_auth_failure(client_ip).await {
        state
            .metrics
            .rejected_requests
            .fetch_add(1, Ordering::Relaxed);
        return (StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response();
    }


    let channel_opt = {
        let mut map = state.channels.write().await;
        match map.get(&channel_id) {
            Some(ch) if now >= ch.expires_at => {
                map.remove(&channel_id);
                state
                    .metrics
                    .channels_expired
                    .fetch_add(1, Ordering::Relaxed);
                None
            }
            Some(ch)
                if secret_matches(&ch.join_secret, provided_secret)
                    && ch.active_connections.load(Ordering::SeqCst)
                        < MAX_CONNECTIONS_PER_CHANNEL =>
            {
                ch.active_connections.fetch_add(1, Ordering::SeqCst);
                Some(ch.clone())
            }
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

    ws.protocols([format!("shadow-v1-{provided_secret}")])
        .on_upgrade(move |socket| handle_socket(socket, channel, state))
}

async fn handle_socket(socket: WebSocket, channel: EphemeralChannel, state: RelayState) {
    let (mut ws_sender, mut ws_receiver) = socket.split();
    let mut rx = channel.tx.subscribe();
    let tx = channel.tx.clone();
    let expires_at = channel.expires_at;
    let active_connections = channel.active_connections.clone();
    let frame_window_start = channel.frame_window_start.clone();
    let frame_window_count = channel.frame_window_count.clone();

    let (close_tx, mut close_rx) = oneshot::channel::<CloseFrame>();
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

    let _reason = tokio::select! {
        res = &mut send_task => {
            recv_task.abort();
            format!("send_task beendet: {:?}", res)
        }
        res = &mut recv_task => {
            send_task.abort();
            format!("recv_task beendet: {:?}", res)
        }
    };
    active_connections.fetch_sub(1, Ordering::SeqCst);
}

#[cfg(test)]
mod tests {
    use super::*;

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
    fn forwarded_client_ip_is_used_only_when_proxy_is_trusted() {
        let mut headers = HeaderMap::new();
        headers.insert("x-forwarded-for", "203.0.113.5".parse().unwrap());
        let peer = ConnectInfo(SocketAddr::from(([127, 0, 0, 1], 8080)));

        assert_eq!(
            request_client_ip(&headers, Some(peer), true),
            IpAddr::V4(Ipv4Addr::new(203, 0, 113, 5))
        );
        assert_eq!(
            request_client_ip(
                &headers,
                Some(ConnectInfo(SocketAddr::from(([127, 0, 0, 1], 8080)))),
                false,
            ),
            IpAddr::V4(Ipv4Addr::LOCALHOST)
        );
    }
}
