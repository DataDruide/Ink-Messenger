use crate::{NetworkEnvelope, NetworkError, NetworkIngress, NetworkTransport, TransportError};

/// Coordinates validated network traffic over a selected transport.
///
/// The node does not decrypt or interpret the end-to-end encrypted payload.
pub struct NetworkNode<T: NetworkTransport> {
    transport: T,
    ingress: NetworkIngress,
}

impl<T: NetworkTransport> NetworkNode<T> {
    pub fn new(transport: T) -> Self {
        Self {
            transport,
            ingress: NetworkIngress::new(),
        }
    }

    pub fn with_replay_capacity(transport: T, capacity: usize) -> Self {
        Self {
            transport,
            ingress: NetworkIngress::with_replay_capacity(capacity),
        }
    }

    /// Sends an envelope after validating its protocol constraints.
    pub async fn send(
        &self,
        envelope: &NetworkEnvelope,
        now_unix_seconds: u64,
    ) -> Result<(), NodeError> {
        envelope
            .validate(now_unix_seconds)
            .map_err(NodeError::InvalidEnvelope)?;

        self.transport
            .send(envelope)
            .await
            .map_err(NodeError::Transport)
    }

    /// Receives and validates one envelope.
    ///
    /// Replayed or invalid messages are rejected before being returned.
    pub async fn receive(
        &mut self,
        now_unix_seconds: u64,
    ) -> Result<Option<NetworkEnvelope>, NodeError> {
        let Some(envelope) = self
            .transport
            .receive()
            .await
            .map_err(NodeError::Transport)?
        else {
            return Ok(None);
        };

        self.ingress
            .accept(envelope, now_unix_seconds)
            .map(Some)
            .map_err(NodeError::InvalidEnvelope)
    }

    pub fn transport_kind(&self) -> crate::TransportKind {
        self.transport.kind()
    }

    pub fn replay_entries(&self) -> usize {
        self.ingress.replay_entries()
    }

    pub fn transport(&self) -> &T {
        &self.transport
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NodeError {
    InvalidEnvelope(NetworkError),
    Transport(TransportError),
}

impl std::fmt::Display for NodeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::InvalidEnvelope(error) => {
                write!(f, "invalid network envelope: {error}")
            }
            Self::Transport(error) => {
                write!(f, "network transport error: {error}")
            }
        }
    }
}

impl std::error::Error for NodeError {}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{TransportFuture, TransportKind, MAX_HOP_LIMIT, PROTOCOL_VERSION};
    use std::{
        collections::VecDeque,
        future::Future,
        pin::Pin,
        sync::{Arc, Mutex},
        task::{Context, Poll, Wake, Waker},
    };

    struct NoopWake;

    impl Wake for NoopWake {
        fn wake(self: Arc<Self>) {}
    }

    fn block_on<F: Future>(future: F) -> F::Output {
        let waker = Waker::from(Arc::new(NoopWake));
        let mut context = Context::from_waker(&waker);
        let mut future = Box::pin(future);

        loop {
            match Pin::as_mut(&mut future).poll(&mut context) {
                Poll::Ready(value) => return value,
                Poll::Pending => std::thread::yield_now(),
            }
        }
    }

    struct FakeTransport {
        incoming: Mutex<VecDeque<NetworkEnvelope>>,
        sent: Mutex<Vec<NetworkEnvelope>>,
        fail: bool,
    }

    impl FakeTransport {
        fn new(incoming: Vec<NetworkEnvelope>) -> Self {
            Self {
                incoming: Mutex::new(incoming.into()),
                sent: Mutex::new(Vec::new()),
                fail: false,
            }
        }

        fn failing() -> Self {
            Self {
                incoming: Mutex::new(VecDeque::new()),
                sent: Mutex::new(Vec::new()),
                fail: true,
            }
        }
    }

    impl NetworkTransport for FakeTransport {
        fn kind(&self) -> TransportKind {
            TransportKind::Relay
        }

        fn send<'a>(
            &'a self,
            envelope: &'a NetworkEnvelope,
        ) -> TransportFuture<'a, Result<(), TransportError>> {
            Box::pin(async move {
                if self.fail {
                    return Err(TransportError::Failed);
                }
                self.sent.lock().unwrap().push(envelope.clone());
                Ok(())
            })
        }

        fn receive<'a>(
            &'a self,
        ) -> TransportFuture<'a, Result<Option<NetworkEnvelope>, TransportError>> {
            Box::pin(async move {
                if self.fail {
                    return Err(TransportError::Failed);
                }
                Ok(self.incoming.lock().unwrap().pop_front())
            })
        }
    }

    fn envelope(id: u8) -> NetworkEnvelope {
        NetworkEnvelope {
            protocol_version: PROTOCOL_VERSION,
            message_id: [id; 16],
            destination: [2; 32],
            hop_limit: MAX_HOP_LIMIT,
            expires_at: 1600,
            payload: vec![42; 32],
        }
    }

    #[test]
    fn sends_valid_envelope() {
        let transport = FakeTransport::new(vec![]);
        let node = NetworkNode::new(transport);

        assert!(block_on(node.send(&envelope(1), 1000)).is_ok());
        assert_eq!(node.transport().sent.lock().unwrap().len(), 1);
        assert_eq!(node.transport_kind(), TransportKind::Relay);
    }

    #[test]
    fn rejects_invalid_envelope_before_sending() {
        let transport = FakeTransport::new(vec![]);
        let node = NetworkNode::new(transport);
        let mut invalid = envelope(1);
        invalid.hop_limit = 0;

        assert!(matches!(
            block_on(node.send(&invalid, 1000)),
            Err(NodeError::InvalidEnvelope(NetworkError::InvalidHopLimit))
        ));
        assert!(node.transport().sent.lock().unwrap().is_empty());
    }

    #[test]
    fn receives_and_rejects_replayed_envelope() {
        let transport = FakeTransport::new(vec![envelope(1), envelope(1)]);
        let mut node = NetworkNode::new(transport);

        assert!(block_on(node.receive(1000)).unwrap().is_some());
        assert_eq!(
            block_on(node.receive(1001)),
            Err(NodeError::InvalidEnvelope(NetworkError::DuplicateMessage))
        );
        assert_eq!(node.replay_entries(), 1);
    }

    #[test]
    fn propagates_transport_errors() {
        let transport = FakeTransport::failing();
        let node = NetworkNode::new(transport);

        assert_eq!(
            block_on(node.send(&envelope(1), 1000)),
            Err(NodeError::Transport(TransportError::Failed))
        );
    }
}
