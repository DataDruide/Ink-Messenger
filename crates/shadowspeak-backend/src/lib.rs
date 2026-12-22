pub mod auth;
pub mod config;

use axum::{
    extract::{DefaultBodyLimit, State},
    http::StatusCode,
    response::IntoResponse,
    routing::get,
    Json, Router,
};
use rand::{rngs::OsRng, RngCore};
use serde::Serialize;
use sha2::{Digest, Sha256};
use sqlx::PgPool;
use std::{
    collections::HashMap,
    net::IpAddr,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

const CHALLENGE_RATE_WINDOW: Duration = Duration::from_secs(60);
const MAX_CHALLENGES_PER_WINDOW: usize = 5;
const MAX_TRACKED_CHALLENGE_IPS: usize = 4096;
const CHALLENGE_RATE_SALT_ROTATION: Duration = Duration::from_secs(3600);

struct ChallengeRateWindow {
    started_at: Instant,
    count: usize,
}

struct ChallengeRateState {
    salt: [u8; 32],
    rotated_at: Instant,
    windows: HashMap<[u8; 32], ChallengeRateWindow>,
}

pub struct ChallengeRateLimiter {
    state: Mutex<ChallengeRateState>,
}

impl ChallengeRateLimiter {
    pub fn new() -> Self {
        let mut salt = [0u8; 32];
        OsRng.fill_bytes(&mut salt);

        Self {
            state: Mutex::new(ChallengeRateState {
                salt,
                rotated_at: Instant::now(),
                windows: HashMap::new(),
            }),
        }
    }

    pub fn allow(&self, ip: IpAddr) -> bool {
        let now = Instant::now();
        let mut state = match self.state.lock() {
            Ok(state) => state,
            Err(_) => return false,
        };

        if now.saturating_duration_since(state.rotated_at) >= CHALLENGE_RATE_SALT_ROTATION {
            OsRng.fill_bytes(&mut state.salt);
            state.rotated_at = now;
            state.windows.clear();
        }

        let mut hasher = Sha256::new();
        hasher.update(state.salt);
        match ip {
            IpAddr::V4(address) => {
                hasher.update([4u8]);
                hasher.update(address.octets());
            }
            IpAddr::V6(address) => {
                hasher.update([6u8]);
                hasher.update(address.octets());
            }
        }
        let bucket: [u8; 32] = hasher.finalize().into();

        state.windows.retain(|_, window| {
            now.saturating_duration_since(window.started_at) < CHALLENGE_RATE_WINDOW
        });

        if !state.windows.contains_key(&bucket) && state.windows.len() >= MAX_TRACKED_CHALLENGE_IPS
        {
            return false;
        }

        let window = state.windows.entry(bucket).or_insert(ChallengeRateWindow {
            started_at: now,
            count: 0,
        });

        if now.saturating_duration_since(window.started_at) >= CHALLENGE_RATE_WINDOW {
            window.started_at = now;
            window.count = 0;
        }

        if window.count >= MAX_CHALLENGES_PER_WINDOW {
            return false;
        }

        window.count += 1;
        true
    }
}

impl Default for ChallengeRateLimiter {
    fn default() -> Self {
        Self::new()
    }
}

#[derive(Clone)]
pub struct AppState {
    pub db: PgPool,
    pub jwt_secret: [u8; 32],
    pub challenge_rate_limiter: Arc<ChallengeRateLimiter>,
    pub trust_proxy_headers: bool,
}

#[derive(Serialize)]
struct HealthResponse {
    status: &'static str,
    service: &'static str,
}

#[derive(Serialize)]
struct ReadyResponse {
    status: &'static str,
    service: &'static str,
    database: &'static str,
}

pub fn app_router(state: AppState) -> Router {
    let auth = auth::auth_router();

    Router::new()
        .nest("/api/v1", auth)
        .route("/healthz", get(health))
        .route("/readyz", get(readiness))
        .route("/api/v1", get(api_info))
        .layer(DefaultBodyLimit::max(16 * 1024))
        .with_state(state)
}

async fn health() -> Json<HealthResponse> {
    Json(HealthResponse {
        status: "ok",
        service: "shadowspeak-backend",
    })
}

async fn readiness(
    State(state): State<AppState>,
) -> Result<Json<ReadyResponse>, (StatusCode, Json<ReadyResponse>)> {
    if sqlx::query("SELECT 1").execute(&state.db).await.is_err() {
        return Err((
            StatusCode::SERVICE_UNAVAILABLE,
            Json(ReadyResponse {
                status: "unavailable",
                service: "shadowspeak-backend",
                database: "unavailable",
            }),
        ));
    }

    Ok(Json(ReadyResponse {
        status: "ready",
        service: "shadowspeak-backend",
        database: "connected",
    }))
}

async fn api_info() -> impl IntoResponse {
    Json(serde_json::json!({
        "service": "shadowspeak-backend",
        "api_version": "v1",
        "status": "available"
    }))
}

#[cfg(test)]
mod challenge_rate_limiter_tests {
    use super::*;
    use std::net::IpAddr;

    #[test]
    fn allows_five_challenges_and_rejects_the_sixth() {
        let limiter = ChallengeRateLimiter::new();
        let ip: IpAddr = "192.0.2.10".parse().unwrap();

        for attempt in 1..=MAX_CHALLENGES_PER_WINDOW {
            assert!(
                limiter.allow(ip),
                "Challenge {attempt} hätte erlaubt werden müssen"
            );
        }

        assert!(
            !limiter.allow(ip),
            "Die sechste Challenge muss abgelehnt werden"
        );
    }

    #[test]
    fn rate_limits_are_isolated_per_ip() {
        let limiter = ChallengeRateLimiter::new();
        let first_ip: IpAddr = "192.0.2.10".parse().unwrap();
        let second_ip: IpAddr = "192.0.2.11".parse().unwrap();

        for _ in 0..MAX_CHALLENGES_PER_WINDOW {
            assert!(limiter.allow(first_ip));
        }

        assert!(!limiter.allow(first_ip));
        assert!(
            limiter.allow(second_ip),
            "Eine andere IP muss ein eigenes Limit erhalten"
        );
    }

    #[test]
    fn ipv4_and_ipv6_addresses_use_separate_buckets() {
        let limiter = ChallengeRateLimiter::new();
        let ipv4: IpAddr = "192.0.2.10".parse().unwrap();
        let ipv6: IpAddr = "2001:db8::10".parse().unwrap();

        for _ in 0..MAX_CHALLENGES_PER_WINDOW {
            assert!(limiter.allow(ipv4));
        }

        assert!(!limiter.allow(ipv4));
        assert!(limiter.allow(ipv6));
    }
}
