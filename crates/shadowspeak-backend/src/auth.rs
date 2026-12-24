use axum::{
    extract::{ConnectInfo, State},
    http::{
        header::{AUTHORIZATION, RETRY_AFTER},
        HeaderMap, StatusCode,
    },
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::{Signature, Verifier, VerifyingKey};
use jsonwebtoken::{decode, encode, Algorithm, DecodingKey, EncodingKey, Header, Validation};
use rand::{rngs::OsRng, RngCore};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::HashSet,
    net::{IpAddr, Ipv4Addr, SocketAddr},
    time::{SystemTime, UNIX_EPOCH},
};
use uuid::Uuid;

const CHALLENGE_TTL_SECONDS: i64 = 300;
const SIGNATURE_DOMAIN: &[u8] = b"SHADOWSPEAK_DEVICE_REGISTRATION_V1";
const DEVICE_LOGIN_SIGNATURE_DOMAIN: &[u8] = b"SHADOWSPEAK_DEVICE_LOGIN_V1";
const ACCESS_TOKEN_TTL_SECONDS: usize = 300;
const REFRESH_TOKEN_TTL_SECONDS: i64 = 30 * 24 * 60 * 60;
const JWT_ISSUER: &str = "shadowspeak-backend";
const JWT_AUDIENCE: &str = "shadowspeak-api";

pub type AuthState = crate::AppState;

#[derive(Deserialize)]
pub struct ChallengeRequest {
    pub device_public_key: String,
}

#[derive(Serialize)]
pub struct ChallengeResponse {
    pub challenge_id: Uuid,
    pub nonce: String,
    pub expires_in: u64,
}

#[derive(Deserialize)]
pub struct RegisterRequest {
    pub challenge_id: Uuid,
    pub nonce: String,
    pub device_public_key: String,
    pub signature: String,
    pub display_name: Option<String>,
}

#[derive(Deserialize)]
pub struct DeviceLoginRequest {
    pub challenge_id: Uuid,
    pub nonce: String,
    pub device_public_key: String,
    pub signature: String,
}

#[derive(Serialize)]
pub struct RegisterResponse {
    pub account_id: Uuid,
    pub device_id: Uuid,
    pub status: &'static str,
    pub access_token: String,
    pub refresh_token: String,
    pub token_type: &'static str,
    pub expires_in: u64,
}

#[derive(Debug, Serialize, Deserialize)]
struct AccessClaims {
    iss: String,
    aud: String,
    sub: String,
    sid: String,
    did: String,
    iat: usize,
    nbf: usize,
    exp: usize,
    typ: String,
}

fn decode_fixed<const N: usize>(value: &str) -> Option<[u8; N]> {
    let decoded = URL_SAFE_NO_PAD.decode(value).ok()?;
    decoded.try_into().ok()
}

fn decode_refresh_token(token: &str) -> Option<[u8; 32]> {
    // 32 Bytes entsprechen bei Base64URL ohne Padding exakt 43 Zeichen.
    if token.len() != 43 {
        return None;
    }

    decode_fixed::<32>(token)
}

fn registration_message(challenge_id: Uuid, nonce: &[u8; 32], public_key: &[u8; 32]) -> Vec<u8> {
    let mut message = Vec::with_capacity(SIGNATURE_DOMAIN.len() + 16 + 32 + 32);

    message.extend_from_slice(SIGNATURE_DOMAIN);
    message.extend_from_slice(challenge_id.as_bytes());
    message.extend_from_slice(nonce);
    message.extend_from_slice(public_key);
    message
}

pub fn registration_signing_message(
    challenge_id: Uuid,
    nonce: &[u8; 32],
    public_key: &[u8; 32],
) -> Vec<u8> {
    registration_message(challenge_id, nonce, public_key)
}

fn device_login_message(challenge_id: Uuid, nonce: &[u8; 32], public_key: &[u8; 32]) -> Vec<u8> {
    let mut message = Vec::with_capacity(DEVICE_LOGIN_SIGNATURE_DOMAIN.len() + 16 + 32 + 32);

    message.extend_from_slice(DEVICE_LOGIN_SIGNATURE_DOMAIN);
    message.extend_from_slice(challenge_id.as_bytes());
    message.extend_from_slice(nonce);
    message.extend_from_slice(public_key);
    message
}

pub fn device_login_signing_message(
    challenge_id: Uuid,
    nonce: &[u8; 32],
    public_key: &[u8; 32],
) -> Vec<u8> {
    device_login_message(challenge_id, nonce, public_key)
}

pub fn auth_router() -> Router<AuthState> {
    Router::new()
        .route("/auth/challenges", post(create_challenge))
        .route("/auth/register", post(register_device))
        .route("/auth/device-challenges", post(create_device_challenge))
        .route("/auth/device-login", post(device_login))
        .route("/auth/refresh", post(refresh_session))
        .route("/auth/me", get(authenticated_me))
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

async fn create_challenge(
    State(state): State<AuthState>,
    connect_info: Option<ConnectInfo<SocketAddr>>,
    headers: HeaderMap,
    Json(request): Json<ChallengeRequest>,
) -> Result<Json<ChallengeResponse>, Response> {
    let client_ip = request_client_ip(&headers, connect_info, state.trust_proxy_headers);

    if !state.challenge_rate_limiter.allow(client_ip) {
        return Err((StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response());
    }

    let public_key = decode_fixed::<32>(&request.device_public_key)
        .ok_or_else(|| StatusCode::BAD_REQUEST.into_response())?;

    VerifyingKey::from_bytes(&public_key).map_err(|_| StatusCode::BAD_REQUEST.into_response())?;

    let challenge_id = Uuid::new_v4();
    let mut nonce = [0u8; 32];
    OsRng.fill_bytes(&mut nonce);

    sqlx::query(
        r#"
        INSERT INTO auth_challenges
            (id, purpose, account_id, device_public_key, nonce, expires_at)
        VALUES
            ($1, 'initial_registration', NULL, $2, $3,
             NOW() + ($4 * INTERVAL '1 second'))
        "#,
    )
    .bind(challenge_id)
    .bind(public_key.as_slice())
    .bind(nonce.as_slice())
    .bind(CHALLENGE_TTL_SECONDS)
    .execute(&state.db)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response())?;

    Ok(Json(ChallengeResponse {
        challenge_id,
        nonce: URL_SAFE_NO_PAD.encode(nonce),
        expires_in: CHALLENGE_TTL_SECONDS as u64,
    }))
}

async fn create_device_challenge(
    State(state): State<AuthState>,
    connect_info: Option<ConnectInfo<SocketAddr>>,
    headers: HeaderMap,
    Json(request): Json<ChallengeRequest>,
) -> Result<Json<ChallengeResponse>, Response> {
    let client_ip = request_client_ip(&headers, connect_info, state.trust_proxy_headers);

    if !state.challenge_rate_limiter.allow(client_ip) {
        return Err((StatusCode::TOO_MANY_REQUESTS, [(RETRY_AFTER, "60")]).into_response());
    }

    let public_key = decode_fixed::<32>(&request.device_public_key)
        .ok_or_else(|| StatusCode::BAD_REQUEST.into_response())?;

    VerifyingKey::from_bytes(&public_key).map_err(|_| StatusCode::BAD_REQUEST.into_response())?;

    let account_id: Option<Uuid> = sqlx::query_scalar(
        r#"
        SELECT a.id
        FROM accounts a
        INNER JOIN devices d ON d.account_id = a.id
        WHERE a.identity_public_key = $1
          AND d.public_key = $1
          AND a.status = 'active'
          AND d.status = 'active'
          AND d.revoked_at IS NULL
        "#,
    )
    .bind(public_key.as_slice())
    .fetch_optional(&state.db)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response())?;

    let account_id = account_id.ok_or_else(|| StatusCode::NOT_FOUND.into_response())?;

    let challenge_id = Uuid::new_v4();
    let mut nonce = [0u8; 32];
    OsRng.fill_bytes(&mut nonce);

    sqlx::query(
        r#"
        INSERT INTO auth_challenges
            (id, purpose, account_id, device_public_key, nonce, expires_at)
        VALUES
            ($1, 'device_enrollment', $2, $3, $4,
             NOW() + ($5 * INTERVAL '1 second'))
        "#,
    )
    .bind(challenge_id)
    .bind(account_id)
    .bind(public_key.as_slice())
    .bind(nonce.as_slice())
    .bind(CHALLENGE_TTL_SECONDS)
    .execute(&state.db)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response())?;

    Ok(Json(ChallengeResponse {
        challenge_id,
        nonce: URL_SAFE_NO_PAD.encode(nonce),
        expires_in: CHALLENGE_TTL_SECONDS as u64,
    }))
}

async fn device_login(
    State(state): State<AuthState>,
    connect_info: Option<ConnectInfo<SocketAddr>>,
    headers: HeaderMap,
    Json(request): Json<DeviceLoginRequest>,
) -> Result<Json<RegisterResponse>, StatusCode> {
    let client_ip = request_client_ip(&headers, connect_info, state.trust_proxy_headers);

    if !state.challenge_rate_limiter.allow(client_ip) {
        return Err(StatusCode::TOO_MANY_REQUESTS);
    }

    let public_key =
        decode_fixed::<32>(&request.device_public_key).ok_or(StatusCode::BAD_REQUEST)?;
    let nonce = decode_fixed::<32>(&request.nonce).ok_or(StatusCode::BAD_REQUEST)?;
    let signature_bytes = decode_fixed::<64>(&request.signature).ok_or(StatusCode::BAD_REQUEST)?;

    let verifying_key =
        VerifyingKey::from_bytes(&public_key).map_err(|_| StatusCode::BAD_REQUEST)?;
    let signature = Signature::from_bytes(&signature_bytes);

    let mut tx = state
        .db
        .begin()
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    let challenge = sqlx::query_as::<_, (Vec<u8>, Vec<u8>, String, Option<Uuid>, bool)>(
        r#"
        SELECT device_public_key, nonce, purpose, account_id,
               (expires_at > NOW() AND consumed_at IS NULL)
        FROM auth_challenges
        WHERE id = $1
        FOR UPDATE
        "#,
    )
    .bind(request.challenge_id)
    .fetch_optional(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?
    .ok_or(StatusCode::UNAUTHORIZED)?;

    let (stored_key, stored_nonce, purpose, challenge_account_id, is_valid) = challenge;

    if !is_valid
        || purpose != "device_enrollment"
        || stored_key.as_slice() != public_key
        || stored_nonce.as_slice() != nonce
    {
        return Err(StatusCode::UNAUTHORIZED);
    }

    let account_id = challenge_account_id.ok_or(StatusCode::UNAUTHORIZED)?;

    let message = device_login_message(request.challenge_id, &nonce, &public_key);
    verifying_key
        .verify(&message, &signature)
        .map_err(|_| StatusCode::UNAUTHORIZED)?;

    // Account und Gerät während der Statusprüfung und Sitzungserstellung sperren.
    let active_device = sqlx::query_as::<_, (Uuid, Uuid)>(
        r#"
        SELECT a.id, d.id
        FROM accounts a
        INNER JOIN devices d ON d.account_id = a.id
        WHERE a.id = $1
          AND a.identity_public_key = $2
          AND d.public_key = $2
          AND a.status = 'active'
          AND d.status = 'active'
          AND d.revoked_at IS NULL
        FOR UPDATE OF a, d
        "#,
    )
    .bind(account_id)
    .bind(public_key.as_slice())
    .fetch_optional(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?
    .ok_or(StatusCode::UNAUTHORIZED)?;

    let (account_id, device_id) = active_device;
    let session_id = Uuid::new_v4();
    let token_family_id = Uuid::new_v4();

    let mut refresh_bytes = [0u8; 32];
    OsRng.fill_bytes(&mut refresh_bytes);

    let refresh_token = URL_SAFE_NO_PAD.encode(refresh_bytes);
    let refresh_token_hash: [u8; 32] = Sha256::digest(refresh_bytes).into();
    refresh_bytes.fill(0);

    let access_token = issue_access_token(&state.jwt_secret, account_id, session_id, device_id)?;

    sqlx::query(
        r#"
        INSERT INTO sessions
            (id, account_id, device_id, refresh_token_hash,
             token_family_id, expires_at)
        VALUES
            ($1, $2, $3, $4, $5,
             NOW() + ($6 * INTERVAL '1 second'))
        "#,
    )
    .bind(session_id)
    .bind(account_id)
    .bind(device_id)
    .bind(refresh_token_hash.as_slice())
    .bind(token_family_id)
    .bind(REFRESH_TOKEN_TTL_SECONDS)
    .execute(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    sqlx::query(
        "INSERT INTO audit_events (id, account_id, device_id, event_type) VALUES ($1, $2, $3, $4)",
    )
    .bind(Uuid::new_v4())
    .bind(account_id)
    .bind(device_id)
    .bind("device_session_recovered")
    .execute(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    let consumed = sqlx::query(
        "UPDATE auth_challenges SET consumed_at = NOW() WHERE id = $1 AND consumed_at IS NULL",
    )
    .bind(request.challenge_id)
    .execute(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    if consumed.rows_affected() != 1 {
        return Err(StatusCode::UNAUTHORIZED);
    }

    tx.commit()
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    Ok(Json(RegisterResponse {
        account_id,
        device_id,
        status: "recovered",
        access_token,
        refresh_token,
        token_type: "Bearer",
        expires_in: ACCESS_TOKEN_TTL_SECONDS as u64,
    }))
}

async fn register_device(
    axum::extract::State(state): axum::extract::State<AuthState>,
    Json(request): Json<RegisterRequest>,
) -> Result<Json<RegisterResponse>, StatusCode> {
    let public_key =
        decode_fixed::<32>(&request.device_public_key).ok_or(StatusCode::BAD_REQUEST)?;
    let nonce = decode_fixed::<32>(&request.nonce).ok_or(StatusCode::BAD_REQUEST)?;
    let signature_bytes = decode_fixed::<64>(&request.signature).ok_or(StatusCode::BAD_REQUEST)?;

    let verifying_key =
        VerifyingKey::from_bytes(&public_key).map_err(|_| StatusCode::BAD_REQUEST)?;
    let signature = Signature::from_bytes(&signature_bytes);

    if let Some(name) = request.display_name.as_deref() {
        if name.trim().is_empty() || name.chars().count() > 80 {
            return Err(StatusCode::BAD_REQUEST);
        }
    }

    let mut tx = state
        .db
        .begin()
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    let challenge = sqlx::query_as::<_, (Vec<u8>, Vec<u8>, String, Option<Uuid>, bool)>(
        r#"
        SELECT device_public_key, nonce, purpose, account_id,
               (expires_at > NOW() AND consumed_at IS NULL)
        FROM auth_challenges
        WHERE id = $1
        FOR UPDATE
        "#,
    )
    .bind(request.challenge_id)
    .fetch_optional(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?
    .ok_or(StatusCode::UNAUTHORIZED)?;

    let (stored_key, stored_nonce, purpose, account_id, is_valid) = challenge;

    if !is_valid
        || purpose != "initial_registration"
        || account_id.is_some()
        || stored_key.as_slice() != public_key
        || stored_nonce.as_slice() != nonce
    {
        return Err(StatusCode::UNAUTHORIZED);
    }

    let message = registration_message(request.challenge_id, &nonce, &public_key);

    verifying_key
        .verify(&message, &signature)
        .map_err(|_| StatusCode::UNAUTHORIZED)?;

    let account_id = Uuid::new_v4();
    let device_id = Uuid::new_v4();
    let session_id = Uuid::new_v4();
    let token_family_id = Uuid::new_v4();

    let mut refresh_bytes = [0u8; 32];
    OsRng.fill_bytes(&mut refresh_bytes);

    let refresh_token = URL_SAFE_NO_PAD.encode(refresh_bytes);
    let refresh_token_hash: [u8; 32] = Sha256::digest(refresh_bytes).into();

    refresh_bytes.fill(0);

    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?
        .as_secs() as usize;

    let claims = AccessClaims {
        iss: JWT_ISSUER.to_string(),
        aud: JWT_AUDIENCE.to_string(),
        sub: account_id.to_string(),
        sid: session_id.to_string(),
        did: device_id.to_string(),
        iat: now,
        nbf: now,
        exp: now + ACCESS_TOKEN_TTL_SECONDS,
        typ: "access".to_string(),
    };

    let access_token = encode(
        &Header::new(Algorithm::HS256),
        &claims,
        &EncodingKey::from_secret(&state.jwt_secret),
    )
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    sqlx::query("INSERT INTO accounts (id, identity_public_key) VALUES ($1, $2)")
        .bind(account_id)
        .bind(public_key.as_slice())
        .execute(&mut *tx)
        .await
        .map_err(|_| StatusCode::CONFLICT)?;

    sqlx::query(
        r#"
        INSERT INTO devices (id, account_id, public_key, display_name, role)
        VALUES ($1, $2, $3, $4, 'admin')
        "#,
    )
    .bind(device_id)
    .bind(account_id)
    .bind(public_key.as_slice())
    .bind(request.display_name.as_deref().map(str::trim))
    .execute(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    sqlx::query(
        r#"
        INSERT INTO sessions
            (id, account_id, device_id, refresh_token_hash,
             token_family_id, expires_at)
        VALUES
            ($1, $2, $3, $4, $5,
             NOW() + ($6 * INTERVAL '1 second'))
        "#,
    )
    .bind(session_id)
    .bind(account_id)
    .bind(device_id)
    .bind(refresh_token_hash.as_slice())
    .bind(token_family_id)
    .bind(REFRESH_TOKEN_TTL_SECONDS)
    .execute(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    sqlx::query(
        "INSERT INTO audit_events (id, account_id, device_id, event_type) VALUES ($1, $2, $3, $4)",
    )
    .bind(Uuid::new_v4())
    .bind(account_id)
    .bind(device_id)
    .bind("device_registered")
    .execute(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    sqlx::query("UPDATE auth_challenges SET consumed_at = NOW() WHERE id = $1")
        .bind(request.challenge_id)
        .execute(&mut *tx)
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    tx.commit()
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    Ok(Json(RegisterResponse {
        account_id,
        device_id,
        status: "registered",
        access_token,
        refresh_token,
        token_type: "Bearer",
        expires_in: ACCESS_TOKEN_TTL_SECONDS as u64,
    }))
}

#[derive(Deserialize)]
pub struct RefreshRequest {
    pub refresh_token: String,
}

#[derive(Serialize)]
pub struct RefreshResponse {
    pub access_token: String,
    pub refresh_token: String,
    pub token_type: &'static str,
    pub expires_in: u64,
}

fn issue_access_token(
    secret: &[u8; 32],
    account_id: Uuid,
    session_id: Uuid,
    device_id: Uuid,
) -> Result<String, StatusCode> {
    let now = unix_now().map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    let claims = AccessClaims {
        iss: JWT_ISSUER.to_string(),
        aud: JWT_AUDIENCE.to_string(),
        sub: account_id.to_string(),
        sid: session_id.to_string(),
        did: device_id.to_string(),
        iat: now,
        nbf: now,
        exp: now + ACCESS_TOKEN_TTL_SECONDS,
        typ: "access".to_string(),
    };

    encode(
        &Header::new(Algorithm::HS256),
        &claims,
        &EncodingKey::from_secret(secret),
    )
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)
}

async fn refresh_session(
    State(state): State<AuthState>,
    Json(request): Json<RefreshRequest>,
) -> Result<Json<RefreshResponse>, StatusCode> {
    // Refresh-Tokens müssen exakt 32 zufällige Bytes enthalten.
    let mut presented_bytes =
        decode_refresh_token(&request.refresh_token).ok_or(StatusCode::UNAUTHORIZED)?;

    let presented_hash: [u8; 32] = Sha256::digest(presented_bytes).into();
    presented_bytes.fill(0);

    let mut tx = state
        .db
        .begin()
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    // Aktuellen Token suchen und Session-Zeile sperren.
    let active_session = sqlx::query_as::<_, (Uuid, Uuid, Uuid, Uuid)>(
        r#"
        SELECT s.id, s.account_id, s.device_id, s.token_family_id
        FROM sessions s
        INNER JOIN accounts a ON a.id = s.account_id
        INNER JOIN devices d ON d.id = s.device_id
        WHERE s.refresh_token_hash = $1
          AND s.revoked_at IS NULL
          AND s.expires_at > NOW()
          AND a.status = 'active'
          AND d.status = 'active'
          AND d.revoked_at IS NULL
        FOR UPDATE OF s
        "#,
    )
    .bind(presented_hash.as_slice())
    .fetch_optional(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    if let Some((session_id, account_id, device_id, _token_family_id)) = active_session {
        let mut next_bytes = [0u8; 32];
        OsRng.fill_bytes(&mut next_bytes);

        let next_refresh_token = URL_SAFE_NO_PAD.encode(next_bytes);
        let next_hash: [u8; 32] = Sha256::digest(next_bytes).into();
        next_bytes.fill(0);

        let access_token =
            issue_access_token(&state.jwt_secret, account_id, session_id, device_id)?;

        // Alten Token dauerhaft als verbraucht markieren.
        sqlx::query(
            r#"
            INSERT INTO refresh_token_history (token_hash, session_id)
            VALUES ($1, $2)
            "#,
        )
        .bind(presented_hash.as_slice())
        .bind(session_id)
        .execute(&mut *tx)
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

        // Neuen Token als einzigen aktuell gültigen Token speichern.
        let update = sqlx::query(
            r#"
            UPDATE sessions
            SET refresh_token_hash = $1,
                last_used_at = NOW(),
                expires_at = NOW() + ($2 * INTERVAL '1 second')
            WHERE id = $3
              AND revoked_at IS NULL
            "#,
        )
        .bind(next_hash.as_slice())
        .bind(REFRESH_TOKEN_TTL_SECONDS)
        .bind(session_id)
        .execute(&mut *tx)
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

        if update.rows_affected() != 1 {
            return Err(StatusCode::UNAUTHORIZED);
        }

        sqlx::query(
            r#"
            INSERT INTO audit_events (id, account_id, device_id, event_type)
            VALUES ($1, $2, $3, $4)
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(account_id)
        .bind(device_id)
        .bind("session_refreshed")
        .execute(&mut *tx)
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

        tx.commit()
            .await
            .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

        return Ok(Json(RefreshResponse {
            access_token,
            refresh_token: next_refresh_token,
            token_type: "Bearer",
            expires_in: ACCESS_TOKEN_TTL_SECONDS as u64,
        }));
    }

    // Kein aktueller Token: prüfen, ob dieser Token bereits verbraucht wurde.
    let reused_session = sqlx::query_as::<_, (Uuid, Uuid, Uuid, Uuid)>(
        r#"
        SELECT s.id, s.account_id, s.device_id, s.token_family_id
        FROM refresh_token_history h
        INNER JOIN sessions s ON s.id = h.session_id
        WHERE h.token_hash = $1
        FOR UPDATE OF s
        "#,
    )
    .bind(presented_hash.as_slice())
    .fetch_optional(&mut *tx)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    if let Some((_session_id, account_id, device_id, token_family_id)) = reused_session {
        // Replay erkannt: alle Sessions dieser Token-Familie widerrufen.
        sqlx::query(
            r#"
            UPDATE sessions
            SET revoked_at = COALESCE(revoked_at, NOW())
            WHERE token_family_id = $1
            "#,
        )
        .bind(token_family_id)
        .execute(&mut *tx)
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

        sqlx::query(
            r#"
            INSERT INTO audit_events (id, account_id, device_id, event_type)
            VALUES ($1, $2, $3, $4)
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(account_id)
        .bind(device_id)
        .bind("refresh_token_reuse_detected")
        .execute(&mut *tx)
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

        tx.commit()
            .await
            .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

        return Err(StatusCode::UNAUTHORIZED);
    }

    // Unbekannter oder abgelaufener Token.
    tx.rollback()
        .await
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    Err(StatusCode::UNAUTHORIZED)
}

#[derive(Serialize)]
struct MeResponse {
    account_id: Uuid,
    device_id: Uuid,
    session_id: Uuid,
}

fn unix_now() -> Result<usize, ()> {
    Ok(SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| ())?
        .as_secs() as usize)
}

fn decode_access_token(token: &str, secret: &[u8; 32]) -> Result<AccessClaims, ()> {
    let mut validation = Validation::new(Algorithm::HS256);
    validation.set_issuer(&[JWT_ISSUER]);
    validation.set_audience(&[JWT_AUDIENCE]);
    validation.validate_exp = true;
    validation.validate_nbf = true;
    validation.leeway = 0;
    validation.required_spec_claims = HashSet::from([
        "iss".to_string(),
        "aud".to_string(),
        "sub".to_string(),
        "sid".to_string(),
        "did".to_string(),
        "iat".to_string(),
        "nbf".to_string(),
        "exp".to_string(),
        "typ".to_string(),
    ]);

    let token_data = decode::<AccessClaims>(token, &DecodingKey::from_secret(secret), &validation)
        .map_err(|_| ())?;

    let claims = token_data.claims;
    let now = unix_now()?;

    if claims.typ != "access"
        || claims.exp <= claims.iat
        || claims.exp.saturating_sub(claims.iat) > ACCESS_TOKEN_TTL_SECONDS
        || claims.iat > now.saturating_add(30)
        || claims.nbf > now.saturating_add(30)
    {
        return Err(());
    }

    Uuid::parse_str(&claims.sub).map_err(|_| ())?;
    Uuid::parse_str(&claims.sid).map_err(|_| ())?;
    Uuid::parse_str(&claims.did).map_err(|_| ())?;

    Ok(claims)
}

fn bearer_token(headers: &HeaderMap) -> Result<&str, StatusCode> {
    let value = headers
        .get(AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .ok_or(StatusCode::UNAUTHORIZED)?;

    let (scheme, token) = value.split_once(' ').ok_or(StatusCode::UNAUTHORIZED)?;

    if !scheme.eq_ignore_ascii_case("Bearer") || token.is_empty() || token.contains(' ') {
        return Err(StatusCode::UNAUTHORIZED);
    }

    Ok(token)
}

async fn authenticated_me(
    State(state): State<AuthState>,
    headers: HeaderMap,
) -> Result<Json<MeResponse>, StatusCode> {
    let token = bearer_token(&headers)?;
    let claims =
        decode_access_token(token, &state.jwt_secret).map_err(|_| StatusCode::UNAUTHORIZED)?;

    let account_id = Uuid::parse_str(&claims.sub).map_err(|_| StatusCode::UNAUTHORIZED)?;
    let session_id = Uuid::parse_str(&claims.sid).map_err(|_| StatusCode::UNAUTHORIZED)?;
    let device_id = Uuid::parse_str(&claims.did).map_err(|_| StatusCode::UNAUTHORIZED)?;

    let active: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1
            FROM sessions s
            INNER JOIN accounts a ON a.id = s.account_id
            INNER JOIN devices d ON d.id = s.device_id
            WHERE s.id = $1
              AND s.account_id = $2
              AND s.device_id = $3
              AND s.revoked_at IS NULL
              AND s.expires_at > NOW()
              AND a.status = 'active'
              AND d.status = 'active'
              AND d.revoked_at IS NULL
        )
        "#,
    )
    .bind(session_id)
    .bind(account_id)
    .bind(device_id)
    .fetch_one(&state.db)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    if !active {
        return Err(StatusCode::UNAUTHORIZED);
    }

    Ok(Json(MeResponse {
        account_id,
        device_id,
        session_id,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};

    #[test]
    fn registration_message_is_deterministic_and_domain_separated() {
        let id = Uuid::new_v4();
        let nonce = [7u8; 32];
        let key = [9u8; 32];

        let first = registration_signing_message(id, &nonce, &key);
        let second = registration_signing_message(id, &nonce, &key);

        assert_eq!(first, second);
        assert!(first.starts_with(SIGNATURE_DOMAIN));
        assert_ne!(first, registration_signing_message(id, &[8u8; 32], &key));
    }

    #[test]
    fn registration_signature_verifies_and_rejects_tampering() {
        let signing_key = SigningKey::from_bytes(&[42u8; 32]);
        let verifying_key = signing_key.verifying_key();

        let challenge_id = Uuid::new_v4();
        let nonce = [7u8; 32];
        let public_key = verifying_key.to_bytes();

        let message = registration_signing_message(challenge_id, &nonce, &public_key);

        let signature = signing_key.sign(&message);

        assert!(verifying_key.verify(&message, &signature).is_ok());

        let mut tampered_message = message.clone();
        tampered_message.push(0);

        assert!(verifying_key.verify(&tampered_message, &signature).is_err());
    }

    #[test]
    fn fixed_base64_decoder_rejects_wrong_lengths() {
        assert!(decode_fixed::<32>(&URL_SAFE_NO_PAD.encode([1u8; 32])).is_some());
        assert!(decode_fixed::<32>(&URL_SAFE_NO_PAD.encode([1u8; 31])).is_none());

        let valid_refresh = URL_SAFE_NO_PAD.encode([7u8; 32]);
        assert!(decode_refresh_token(&valid_refresh).is_some());
        assert!(decode_refresh_token("invalid").is_none());
        assert!(decode_refresh_token(&URL_SAFE_NO_PAD.encode([8u8; 31])).is_none());
    }

    fn test_claims() -> AccessClaims {
        let now = unix_now().unwrap();

        AccessClaims {
            iss: JWT_ISSUER.to_string(),
            aud: JWT_AUDIENCE.to_string(),
            sub: Uuid::new_v4().to_string(),
            sid: Uuid::new_v4().to_string(),
            did: Uuid::new_v4().to_string(),
            iat: now,
            nbf: now,
            exp: now + ACCESS_TOKEN_TTL_SECONDS,
            typ: "access".to_string(),
        }
    }

    fn test_token(claims: &AccessClaims, secret: &[u8; 32]) -> String {
        encode(
            &Header::new(Algorithm::HS256),
            claims,
            &EncodingKey::from_secret(secret),
        )
        .unwrap()
    }

    #[test]
    fn access_token_accepts_valid_claims() {
        let secret = [11u8; 32];
        let token = test_token(&test_claims(), &secret);

        assert!(decode_access_token(&token, &secret).is_ok());
    }

    #[test]
    fn access_token_rejects_wrong_key_and_tampered_signature() {
        let secret = [11u8; 32];
        let wrong_secret = [12u8; 32];
        let token = test_token(&test_claims(), &secret);

        assert!(decode_access_token(&token, &wrong_secret).is_err());

        let mut tampered = token;
        let last = tampered.pop().unwrap();
        tampered.push(if last == 'A' { 'B' } else { 'A' });

        assert!(decode_access_token(&tampered, &secret).is_err());
    }

    #[test]
    fn access_token_rejects_expired_claims() {
        let secret = [13u8; 32];
        let mut claims = test_claims();
        let now = unix_now().unwrap();

        claims.iat = now.saturating_sub(600);
        claims.nbf = claims.iat;
        claims.exp = now.saturating_sub(300);

        let token = test_token(&claims, &secret);

        assert!(decode_access_token(&token, &secret).is_err());
    }

    #[test]
    fn access_token_rejects_wrong_issuer_audience_and_type() {
        let secret = [14u8; 32];

        let mut claims = test_claims();
        claims.iss = "untrusted-issuer".to_string();
        assert!(decode_access_token(&test_token(&claims, &secret), &secret).is_err());

        let mut claims = test_claims();
        claims.aud = " 다른-api".to_string();
        assert!(decode_access_token(&test_token(&claims, &secret), &secret).is_err());

        let mut claims = test_claims();
        claims.typ = "refresh".to_string();
        assert!(decode_access_token(&test_token(&claims, &secret), &secret).is_err());
    }

    #[test]
    fn access_token_rejects_invalid_ids_excessive_lifetime_and_future_iat() {
        let secret = [15u8; 32];

        let mut claims = test_claims();
        claims.sid = "not-a-uuid".to_string();
        assert!(decode_access_token(&test_token(&claims, &secret), &secret).is_err());

        let mut claims = test_claims();
        claims.exp = claims.iat + ACCESS_TOKEN_TTL_SECONDS + 1;
        assert!(decode_access_token(&test_token(&claims, &secret), &secret).is_err());

        let mut claims = test_claims();
        claims.iat = unix_now().unwrap() + 60;
        claims.nbf = claims.iat;
        claims.exp = claims.iat + ACCESS_TOKEN_TTL_SECONDS;
        assert!(decode_access_token(&test_token(&claims, &secret), &secret).is_err());
    }

    // -----------------------------------------------------------------------
    // PostgreSQL integration tests
    //
    // Ausführung ausschließlich mit:
    // SHADOWSPEAK_TEST_DATABASE_URL=... cargo test -p shadowspeak-backend -- --ignored
    // -----------------------------------------------------------------------

    use sqlx::postgres::PgPoolOptions;

    struct IntegrationDb {
        pool: sqlx::PgPool,
        state: AuthState,
    }

    struct RefreshFixture {
        account_id: Uuid,
        session_id: Uuid,
        token_family_id: Uuid,
        refresh_token: String,
    }

    struct DeviceFixture {
        account_id: Uuid,
        signing_key: ed25519_dalek::SigningKey,
    }

    async fn integration_db() -> IntegrationDb {
        let url = std::env::var("SHADOWSPEAK_TEST_DATABASE_URL")
            .expect("SHADOWSPEAK_TEST_DATABASE_URL muss gesetzt sein");

        let pool = PgPoolOptions::new()
            .max_connections(5)
            .connect(&url)
            .await
            .expect("Verbindung zur Testdatenbank fehlgeschlagen");

        let database_name: String = sqlx::query_scalar("SELECT current_database()")
            .fetch_one(&pool)
            .await
            .expect("Datenbankname konnte nicht gelesen werden");

        assert_eq!(
            database_name,
            "shadowspeak_backend_test",
            "Sicherheitsabbruch: Integrationstests dürfen nur gegen shadowspeak_backend_test laufen"
        );

        sqlx::migrate!("./migrations")
            .run(&pool)
            .await
            .expect("Datenbankmigrationen fehlgeschlagen");

        IntegrationDb {
            pool: pool.clone(),
            state: AuthState {
                db: pool,
                jwt_secret: [91u8; 32],
                challenge_rate_limiter: std::sync::Arc::new(crate::ChallengeRateLimiter::new()),
                trust_proxy_headers: false,
            },
        }
    }

    async fn create_refresh_fixture(db: &IntegrationDb) -> RefreshFixture {
        let account_id = Uuid::new_v4();
        let device_id = Uuid::new_v4();
        let session_id = Uuid::new_v4();
        let token_family_id = Uuid::new_v4();

        let mut identity_key = [0u8; 32];
        let mut device_key = [0u8; 32];
        let mut token_bytes = [0u8; 32];

        OsRng.fill_bytes(&mut identity_key);
        OsRng.fill_bytes(&mut device_key);
        OsRng.fill_bytes(&mut token_bytes);

        let refresh_token = URL_SAFE_NO_PAD.encode(token_bytes);
        let refresh_hash: [u8; 32] = Sha256::digest(token_bytes).into();

        token_bytes.fill(0);

        sqlx::query("INSERT INTO accounts (id, identity_public_key) VALUES ($1, $2)")
            .bind(account_id)
            .bind(identity_key.as_slice())
            .execute(&db.pool)
            .await
            .expect("Testaccount konnte nicht angelegt werden");

        sqlx::query(
            "INSERT INTO devices (id, account_id, public_key, display_name, role)
             VALUES ($1, $2, $3, 'Integration Test', 'admin')",
        )
        .bind(device_id)
        .bind(account_id)
        .bind(device_key.as_slice())
        .execute(&db.pool)
        .await
        .expect("Testgerät konnte nicht angelegt werden");

        sqlx::query(
            "INSERT INTO sessions
                (id, account_id, device_id, refresh_token_hash,
                 token_family_id, expires_at)
             VALUES ($1, $2, $3, $4, $5, NOW() + INTERVAL '1 day')",
        )
        .bind(session_id)
        .bind(account_id)
        .bind(device_id)
        .bind(refresh_hash.as_slice())
        .bind(token_family_id)
        .execute(&db.pool)
        .await
        .expect("Testsitzung konnte nicht angelegt werden");

        RefreshFixture {
            account_id,
            session_id,
            token_family_id,
            refresh_token,
        }
    }

    async fn create_device_fixture(db: &IntegrationDb) -> DeviceFixture {
        let account_id = Uuid::new_v4();
        let device_id = Uuid::new_v4();
        let mut secret = [0u8; 32];
        OsRng.fill_bytes(&mut secret);
        let signing_key = SigningKey::from_bytes(&secret);
        let public_key = signing_key.verifying_key().to_bytes();

        sqlx::query("INSERT INTO accounts (id, identity_public_key) VALUES ($1, $2)")
            .bind(account_id)
            .bind(public_key.as_slice())
            .execute(&db.pool)
            .await
            .expect("Recovery-Testaccount konnte nicht angelegt werden");

        sqlx::query(
            "INSERT INTO devices (id, account_id, public_key, display_name, role)
             VALUES ($1, $2, $3, 'Recovery Integration Test', 'admin')",
        )
        .bind(device_id)
        .bind(account_id)
        .bind(public_key.as_slice())
        .execute(&db.pool)
        .await
        .expect("Recovery-Testgerät konnte nicht angelegt werden");

        DeviceFixture {
            account_id,
            signing_key,
        }
    }

    async fn cleanup_account(db: &IntegrationDb, account_id: Uuid) {
        sqlx::query("DELETE FROM audit_events WHERE account_id = $1")
            .bind(account_id)
            .execute(&db.pool)
            .await
            .expect("Audit-Einträge konnten nicht bereinigt werden");

        sqlx::query("DELETE FROM sessions WHERE account_id = $1")
            .bind(account_id)
            .execute(&db.pool)
            .await
            .expect("Testsitzungen konnten nicht bereinigt werden");

        sqlx::query("DELETE FROM devices WHERE account_id = $1")
            .bind(account_id)
            .execute(&db.pool)
            .await
            .expect("Testgeräte konnten nicht bereinigt werden");

        sqlx::query("DELETE FROM accounts WHERE id = $1")
            .bind(account_id)
            .execute(&db.pool)
            .await
            .expect("Testaccount konnte nicht bereinigt werden");
    }

    async fn refresh(state: AuthState, token: String) -> Result<Json<RefreshResponse>, StatusCode> {
        refresh_session(
            State(state),
            Json(RefreshRequest {
                refresh_token: token,
            }),
        )
        .await
    }

    #[tokio::test]
    #[ignore = "requires isolated PostgreSQL integration database"]
    async fn postgres_registration_creates_account_device_and_session() {
        use ed25519_dalek::Signer;

        let db = integration_db().await;
        let signing_key = SigningKey::from_bytes(&[37u8; 32]);
        let public_key = signing_key.verifying_key().to_bytes();

        let challenge = create_challenge(
            State(db.state.clone()),
            None,
            HeaderMap::new(),
            Json(ChallengeRequest {
                device_public_key: URL_SAFE_NO_PAD.encode(public_key),
            }),
        )
        .await
        .expect("Challenge konnte nicht erstellt werden")
        .0;

        let nonce = decode_fixed::<32>(&challenge.nonce).expect("Challenge-Nonce ist ungültig");

        let message = registration_signing_message(challenge.challenge_id, &nonce, &public_key);

        let signature = signing_key.sign(&message);

        let registration = register_device(
            State(db.state.clone()),
            Json(RegisterRequest {
                challenge_id: challenge.challenge_id,
                nonce: challenge.nonce,
                device_public_key: URL_SAFE_NO_PAD.encode(public_key),
                signature: URL_SAFE_NO_PAD.encode(signature.to_bytes()),
                display_name: Some("PostgreSQL Integration Test".to_string()),
            }),
        )
        .await
        .expect("Geräteregistrierung fehlgeschlagen")
        .0;

        assert_eq!(registration.status, "registered");
        assert_eq!(registration.expires_in, ACCESS_TOKEN_TTL_SECONDS as u64);
        assert!(decode_access_token(&registration.access_token, &db.state.jwt_secret).is_ok());
        assert!(decode_refresh_token(&registration.refresh_token).is_some());

        let account_exists: bool =
            sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE id = $1)")
                .bind(registration.account_id)
                .fetch_one(&db.pool)
                .await
                .unwrap();

        let device_exists: bool = sqlx::query_scalar(
            "SELECT EXISTS(
                SELECT 1 FROM devices
                WHERE id = $1 AND account_id = $2 AND status = 'active'
            )",
        )
        .bind(registration.device_id)
        .bind(registration.account_id)
        .fetch_one(&db.pool)
        .await
        .unwrap();

        let session_exists: bool = sqlx::query_scalar(
            "SELECT EXISTS(
                SELECT 1 FROM sessions
                WHERE account_id = $1 AND device_id = $2
            )",
        )
        .bind(registration.account_id)
        .bind(registration.device_id)
        .fetch_one(&db.pool)
        .await
        .unwrap();

        let challenge_consumed: bool = sqlx::query_scalar(
            "SELECT consumed_at IS NOT NULL
             FROM auth_challenges WHERE id = $1",
        )
        .bind(challenge.challenge_id)
        .fetch_one(&db.pool)
        .await
        .unwrap();

        assert!(account_exists);
        assert!(device_exists);
        assert!(session_exists);
        assert!(challenge_consumed);

        sqlx::query("DELETE FROM auth_challenges WHERE id = $1")
            .bind(challenge.challenge_id)
            .execute(&db.pool)
            .await
            .unwrap();

        cleanup_account(&db, registration.account_id).await;
    }

    #[tokio::test]
    #[ignore = "requires isolated PostgreSQL integration database"]
    async fn postgres_device_login_recovers_session_and_rejects_replay() {
        use ed25519_dalek::Signer;

        let db = integration_db().await;
        let fixture = create_device_fixture(&db).await;
        let public_key = fixture.signing_key.verifying_key().to_bytes();
        let public_key_encoded = URL_SAFE_NO_PAD.encode(public_key);

        let challenge = create_device_challenge(
            State(db.state.clone()),
            None,
            HeaderMap::new(),
            Json(ChallengeRequest {
                device_public_key: public_key_encoded.clone(),
            }),
        )
        .await
        .expect("Device-Challenge konnte nicht erstellt werden")
        .0;

        let nonce =
            decode_fixed::<32>(&challenge.nonce).expect("Device-Challenge-Nonce ist ungültig");
        let message = device_login_signing_message(challenge.challenge_id, &nonce, &public_key);
        let signature = fixture.signing_key.sign(&message);
        let signature_encoded = URL_SAFE_NO_PAD.encode(signature.to_bytes());

        let response = device_login(
            State(db.state.clone()),
            None,
            HeaderMap::new(),
            Json(DeviceLoginRequest {
                challenge_id: challenge.challenge_id,
                nonce: challenge.nonce.clone(),
                device_public_key: public_key_encoded.clone(),
                signature: signature_encoded.clone(),
            }),
        )
        .await
        .expect("Geräte-Session konnte nicht wiederhergestellt werden")
        .0;

        assert_eq!(response.account_id, fixture.account_id);
        assert_eq!(response.status, "recovered");
        assert_eq!(response.expires_in, ACCESS_TOKEN_TTL_SECONDS as u64);
        assert!(decode_access_token(&response.access_token, &db.state.jwt_secret).is_ok());
        assert!(decode_refresh_token(&response.refresh_token).is_some());

        let session_count: i64 =
            sqlx::query_scalar("SELECT COUNT(*) FROM sessions WHERE account_id = $1")
                .bind(fixture.account_id)
                .fetch_one(&db.pool)
                .await
                .unwrap();
        assert_eq!(session_count, 1, "Recovery muss genau eine Session anlegen");

        let audit_count: i64 = sqlx::query_scalar(
            "SELECT COUNT(*) FROM audit_events
             WHERE account_id = $1 AND event_type = 'device_session_recovered'",
        )
        .bind(fixture.account_id)
        .fetch_one(&db.pool)
        .await
        .unwrap();
        assert_eq!(audit_count, 1, "Recovery muss protokolliert werden");

        let challenge_consumed: bool =
            sqlx::query_scalar("SELECT consumed_at IS NOT NULL FROM auth_challenges WHERE id = $1")
                .bind(challenge.challenge_id)
                .fetch_one(&db.pool)
                .await
                .unwrap();
        assert!(challenge_consumed, "Challenge muss atomar verbraucht sein");

        let replay = device_login(
            State(db.state.clone()),
            None,
            HeaderMap::new(),
            Json(DeviceLoginRequest {
                challenge_id: challenge.challenge_id,
                nonce: challenge.nonce,
                device_public_key: public_key_encoded,
                signature: signature_encoded,
            }),
        )
        .await;
        assert!(matches!(replay, Err(StatusCode::UNAUTHORIZED)));

        cleanup_account(&db, fixture.account_id).await;
    }

    #[tokio::test]
    #[ignore = "requires isolated PostgreSQL integration database"]
    async fn postgres_device_login_rejects_revoked_device() {
        use ed25519_dalek::Signer;

        let db = integration_db().await;
        let fixture = create_device_fixture(&db).await;
        let public_key = fixture.signing_key.verifying_key().to_bytes();
        let public_key_encoded = URL_SAFE_NO_PAD.encode(public_key);

        let challenge = create_device_challenge(
            State(db.state.clone()),
            None,
            HeaderMap::new(),
            Json(ChallengeRequest {
                device_public_key: public_key_encoded.clone(),
            }),
        )
        .await
        .expect("Device-Challenge konnte nicht erstellt werden")
        .0;

        sqlx::query(
            "UPDATE devices SET status = 'revoked', revoked_at = NOW()
             WHERE account_id = $1 AND public_key = $2",
        )
        .bind(fixture.account_id)
        .bind(public_key.as_slice())
        .execute(&db.pool)
        .await
        .expect("Testgerät konnte nicht widerrufen werden");

        let nonce =
            decode_fixed::<32>(&challenge.nonce).expect("Device-Challenge-Nonce ist ungültig");
        let message = device_login_signing_message(challenge.challenge_id, &nonce, &public_key);
        let signature = fixture.signing_key.sign(&message);

        let result = device_login(
            State(db.state.clone()),
            None,
            HeaderMap::new(),
            Json(DeviceLoginRequest {
                challenge_id: challenge.challenge_id,
                nonce: challenge.nonce,
                device_public_key: public_key_encoded,
                signature: URL_SAFE_NO_PAD.encode(signature.to_bytes()),
            }),
        )
        .await;

        assert!(matches!(result, Err(StatusCode::UNAUTHORIZED)));

        let session_count: i64 =
            sqlx::query_scalar("SELECT COUNT(*) FROM sessions WHERE account_id = $1")
                .bind(fixture.account_id)
                .fetch_one(&db.pool)
                .await
                .unwrap();
        assert_eq!(
            session_count, 0,
            "Widerrufenes Gerät darf keine Session erhalten"
        );

        cleanup_account(&db, fixture.account_id).await;
    }

    #[tokio::test]
    #[ignore = "requires isolated PostgreSQL integration database"]
    async fn postgres_refresh_rotates_token_and_records_old_hash() {
        let db = integration_db().await;
        let fixture = create_refresh_fixture(&db).await;

        let old_bytes = decode_refresh_token(&fixture.refresh_token).unwrap();
        let old_hash: [u8; 32] = Sha256::digest(old_bytes).into();

        let response = refresh(db.state.clone(), fixture.refresh_token.clone())
            .await
            .expect("Refresh-Rotation fehlgeschlagen")
            .0;

        assert_ne!(response.refresh_token, fixture.refresh_token);
        assert!(decode_refresh_token(&response.refresh_token).is_some());
        assert!(decode_access_token(&response.access_token, &db.state.jwt_secret).is_ok());

        let current_hash: Vec<u8> =
            sqlx::query_scalar("SELECT refresh_token_hash FROM sessions WHERE id = $1")
                .bind(fixture.session_id)
                .fetch_one(&db.pool)
                .await
                .unwrap();

        let history_exists: bool = sqlx::query_scalar(
            "SELECT EXISTS(
                SELECT 1 FROM refresh_token_history
                WHERE token_hash = $1 AND session_id = $2
            )",
        )
        .bind(old_hash.as_slice())
        .bind(fixture.session_id)
        .fetch_one(&db.pool)
        .await
        .unwrap();

        let new_bytes = decode_refresh_token(&response.refresh_token).unwrap();
        let expected_hash: [u8; 32] = Sha256::digest(new_bytes).into();

        assert_eq!(current_hash, expected_hash.as_slice());
        assert!(history_exists);

        cleanup_account(&db, fixture.account_id).await;
    }

    #[tokio::test]
    #[ignore = "requires isolated PostgreSQL integration database"]
    async fn postgres_refresh_replay_revokes_token_family() {
        let db = integration_db().await;
        let fixture = create_refresh_fixture(&db).await;

        let rotated = refresh(db.state.clone(), fixture.refresh_token.clone())
            .await
            .expect("Erste Refresh-Anfrage muss erfolgreich sein");

        let replay = refresh(db.state.clone(), fixture.refresh_token.clone()).await;

        assert!(matches!(replay, Err(StatusCode::UNAUTHORIZED)));

        let revoked: bool = sqlx::query_scalar(
            "SELECT revoked_at IS NOT NULL
             FROM sessions WHERE id = $1 AND token_family_id = $2",
        )
        .bind(fixture.session_id)
        .bind(fixture.token_family_id)
        .fetch_one(&db.pool)
        .await
        .unwrap();

        assert!(revoked, "Replay muss die Token-Familie widerrufen");

        drop(rotated);
        cleanup_account(&db, fixture.account_id).await;
    }

    #[tokio::test]
    #[ignore = "requires isolated PostgreSQL integration database"]
    async fn postgres_parallel_refresh_allows_one_rotation_then_detects_replay() {
        let db = integration_db().await;
        let fixture = create_refresh_fixture(&db).await;

        let first = refresh(db.state.clone(), fixture.refresh_token.clone());

        let second = refresh(db.state.clone(), fixture.refresh_token.clone());

        let (first_result, second_result) = tokio::join!(first, second);

        let successes = usize::from(first_result.is_ok()) + usize::from(second_result.is_ok());

        let unauthorized = usize::from(matches!(
            &first_result,
            Err(status) if *status == StatusCode::UNAUTHORIZED
        )) + usize::from(matches!(
            &second_result,
            Err(status) if *status == StatusCode::UNAUTHORIZED
        ));

        assert_eq!(successes, 1, "Genau eine Rotation darf erfolgreich sein");
        assert_eq!(
            unauthorized, 1,
            "Die zweite Anfrage muss als Replay abgewiesen werden"
        );

        let revoked: bool = sqlx::query_scalar(
            "SELECT revoked_at IS NOT NULL
             FROM sessions WHERE id = $1",
        )
        .bind(fixture.session_id)
        .fetch_one(&db.pool)
        .await
        .unwrap();

        assert!(revoked, "Paralleler Replay muss die Session widerrufen");

        cleanup_account(&db, fixture.account_id).await;
    }
}

#[cfg(test)]
mod client_ip_extraction_tests {
    use super::*;
    use std::net::{IpAddr, SocketAddr};

    fn peer() -> ConnectInfo<SocketAddr> {
        ConnectInfo("192.0.2.10:8080".parse().unwrap())
    }

    #[test]
    fn trusted_proxy_header_is_used_for_single_ip() {
        let mut headers = HeaderMap::new();
        headers.insert("x-forwarded-for", "198.51.100.20".parse().unwrap());

        let result = request_client_ip(&headers, Some(peer()), true);

        assert_eq!(result, "198.51.100.20".parse::<IpAddr>().unwrap());
    }

    #[test]
    fn untrusted_proxy_header_is_ignored() {
        let mut headers = HeaderMap::new();
        headers.insert("x-forwarded-for", "198.51.100.20".parse().unwrap());

        let result = request_client_ip(&headers, Some(peer()), false);

        assert_eq!(result, "192.0.2.10".parse::<IpAddr>().unwrap());
    }

    #[test]
    fn multiple_forwarded_ips_are_not_trusted() {
        let mut headers = HeaderMap::new();
        headers.insert(
            "x-forwarded-for",
            "198.51.100.20, 203.0.113.30".parse().unwrap(),
        );

        let result = request_client_ip(&headers, Some(peer()), true);

        assert_eq!(result, "192.0.2.10".parse::<IpAddr>().unwrap());
    }

    #[test]
    fn missing_peer_falls_back_to_localhost() {
        let headers = HeaderMap::new();

        let result = request_client_ip(&headers, None, false);

        assert_eq!(result, IpAddr::V4(Ipv4Addr::LOCALHOST));
    }
}
