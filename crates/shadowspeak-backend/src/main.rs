use shadowspeak_backend::{app_router, config::Config, AppState, ChallengeRateLimiter};
use sqlx::postgres::PgPoolOptions;
use std::{error::Error, time::Duration};
use tracing_subscriber::EnvFilter;

#[tokio::main]
async fn main() -> Result<(), Box<dyn Error>> {
    tracing_subscriber::fmt()
        .with_env_filter(
            EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("info")),
        )
        .try_init()
        .ok();

    let config = Config::from_env()?;

    let db = PgPoolOptions::new()
        .max_connections(config.max_connections)
        .acquire_timeout(Duration::from_secs(5))
        .connect(&config.database_url)
        .await?;

    sqlx::migrate!("./migrations").run(&db).await?;

    let state = AppState {
        db: db.clone(),
        jwt_secret: config.jwt_secret,
        challenge_rate_limiter: std::sync::Arc::new(ChallengeRateLimiter::new()),
        trust_proxy_headers: config.trust_proxy_headers,
    };

    // Alte und bereits verbrauchte Challenges regelmäßig entfernen.
    let cleanup_db = db.clone();
    tokio::spawn(async move {
        let mut interval = tokio::time::interval(Duration::from_secs(900));

        loop {
            interval.tick().await;

            match sqlx::query(
                "DELETE FROM auth_challenges
                 WHERE expires_at < NOW() - INTERVAL '1 day'
                    OR consumed_at < NOW() - INTERVAL '1 day'",
            )
            .execute(&cleanup_db)
            .await
            {
                Ok(result) => {
                    let deleted = result.rows_affected();
                    if deleted > 0 {
                        tracing::debug!(deleted, "Old auth challenges removed");
                    }
                }
                Err(error) => {
                    tracing::error!(%error, "Challenge cleanup failed");
                }
            }
        }
    });

    let app = app_router(state);

    let listener = tokio::net::TcpListener::bind(config.bind).await?;

    tracing::info!(
        address = %config.bind,
        "ShadowSpeak backend listening"
    );

    axum::serve(
        listener,
        app.into_make_service_with_connect_info::<std::net::SocketAddr>(),
    )
    .with_graceful_shutdown(shutdown_signal())
    .await?;

    tracing::info!("Backend shutdown complete");
    Ok(())
}

async fn shutdown_signal() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{signal, SignalKind};

        let mut terminate = match signal(SignalKind::terminate()) {
            Ok(signal) => signal,
            Err(error) => {
                tracing::error!(%error, "Could not register SIGTERM handler");
                let _ = tokio::signal::ctrl_c().await;
                return;
            }
        };

        tokio::select! {
            result = tokio::signal::ctrl_c() => {
                if let Err(error) = result {
                    tracing::error!(%error, "Ctrl+C handler failed");
                }
            }
            _ = terminate.recv() => {
                tracing::info!("SIGTERM received");
            }
        }
    }

    #[cfg(not(unix))]
    {
        if let Err(error) = tokio::signal::ctrl_c().await {
            tracing::error!(%error, "Ctrl+C handler failed");
        }
    }
}
