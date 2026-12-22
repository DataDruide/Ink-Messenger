use std::{env, net::SocketAddr};

#[derive(Clone)]
pub struct Config {
    pub bind: SocketAddr,
    pub database_url: String,
    pub max_connections: u32,
    pub jwt_secret: [u8; 32],
    pub trust_proxy_headers: bool,
}

impl Config {
    pub fn from_env() -> Result<Self, Box<dyn std::error::Error>> {
        let bind = env::var("SHADOWSPEAK_BACKEND_BIND")
            .unwrap_or_else(|_| "127.0.0.1:8090".to_string())
            .parse::<SocketAddr>()?;

        let database_url = env::var("DATABASE_URL").map_err(|_| "DATABASE_URL is required")?;

        if !database_url.starts_with("postgres://") && !database_url.starts_with("postgresql://") {
            return Err("DATABASE_URL must use PostgreSQL".into());
        }

        let jwt_secret_encoded =
            env::var("SHADOWSPEAK_JWT_SECRET").map_err(|_| "SHADOWSPEAK_JWT_SECRET is required")?;

        use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};

        let jwt_secret_vec = URL_SAFE_NO_PAD
            .decode(jwt_secret_encoded)
            .map_err(|_| "SHADOWSPEAK_JWT_SECRET must be base64url encoded")?;

        let jwt_secret: [u8; 32] = jwt_secret_vec
            .try_into()
            .map_err(|_| "SHADOWSPEAK_JWT_SECRET must decode to exactly 32 bytes")?;

        let max_connections = env::var("SHADOWSPEAK_BACKEND_MAX_CONNECTIONS")
            .unwrap_or_else(|_| "10".to_string())
            .parse::<u32>()?;

        if !(1..=100).contains(&max_connections) {
            return Err("SHADOWSPEAK_BACKEND_MAX_CONNECTIONS must be between 1 and 100".into());
        }

        let trust_proxy_headers = match env::var("SHADOWSPEAK_BACKEND_TRUST_PROXY") {
            Ok(value) if value.eq_ignore_ascii_case("true") => true,
            Ok(value) if value.eq_ignore_ascii_case("false") => false,
            Ok(_) => {
                return Err("SHADOWSPEAK_BACKEND_TRUST_PROXY must be either true or false".into())
            }
            Err(env::VarError::NotPresent) => false,
            Err(error) => return Err(error.into()),
        };

        Ok(Self {
            bind,
            database_url,
            max_connections,
            jwt_secret,
            trust_proxy_headers,
        })
    }
}
