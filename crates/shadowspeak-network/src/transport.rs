use std::future::Future;
use std::pin::Pin;

use crate::protocol::envelope::NetworkEnvelope;

pub type TransportFuture<'a, T> = Pin<Box<dyn Future<Output = T> + Send + 'a>>;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransportKind {
    Relay,
    DirectPeer,
    Mesh,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransportError {
    Closed,
    Failed,
}

impl std::fmt::Display for TransportError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Closed => write!(f, "transport is closed"),
            Self::Failed => write!(f, "transport operation failed"),
        }
    }
}

impl std::error::Error for TransportError {}

pub trait NetworkTransport: Send + Sync {
    fn kind(&self) -> TransportKind;

    fn send<'a>(
        &'a self,
        envelope: &'a NetworkEnvelope,
    ) -> TransportFuture<'a, Result<(), TransportError>>;

    fn receive<'a>(
        &'a self,
    ) -> TransportFuture<'a, Result<Option<NetworkEnvelope>, TransportError>>;
}
