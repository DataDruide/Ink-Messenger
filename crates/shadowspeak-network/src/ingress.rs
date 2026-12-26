use crate::{NetworkEnvelope, NetworkError, ReplayGuard};

/// Validates incoming envelopes and rejects replayed messages.
///
/// This is a process-local ingress guard. It does not provide
/// replay protection across process restarts or independent nodes.
#[derive(Debug)]
pub struct NetworkIngress {
    replay_guard: ReplayGuard,
}

impl Default for NetworkIngress {
    fn default() -> Self {
        Self::new()
    }
}

impl NetworkIngress {
    pub fn new() -> Self {
        Self {
            replay_guard: ReplayGuard::default(),
        }
    }

    pub fn with_replay_capacity(capacity: usize) -> Self {
        Self {
            replay_guard: ReplayGuard::new(capacity),
        }
    }

    /// Validates an envelope and records its message ID.
    ///
    /// The envelope is returned only after both checks succeed.
    pub fn accept(
        &mut self,
        envelope: NetworkEnvelope,
        now_unix_seconds: u64,
    ) -> Result<NetworkEnvelope, NetworkError> {
        envelope.validate(now_unix_seconds)?;

        self.replay_guard.check_and_record(
            envelope.message_id,
            envelope.expires_at,
            now_unix_seconds,
        )?;

        Ok(envelope)
    }

    pub fn replay_entries(&self) -> usize {
        self.replay_guard.len()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{MAX_HOP_LIMIT, PROTOCOL_VERSION};

    fn valid_envelope(message_id: [u8; 16]) -> NetworkEnvelope {
        NetworkEnvelope {
            protocol_version: PROTOCOL_VERSION,
            message_id,
            destination: [2; 32],
            hop_limit: MAX_HOP_LIMIT,
            expires_at: 1600,
            payload: vec![42; 32],
        }
    }

    #[test]
    fn accepts_valid_message() {
        let mut ingress = NetworkIngress::new();

        let result = ingress.accept(valid_envelope([1; 16]), 1000);

        assert!(result.is_ok());
        assert_eq!(ingress.replay_entries(), 1);
    }

    #[test]
    fn rejects_duplicate_message() {
        let mut ingress = NetworkIngress::new();

        assert!(ingress.accept(valid_envelope([1; 16]), 1000).is_ok());

        assert_eq!(
            ingress.accept(valid_envelope([1; 16]), 1001),
            Err(NetworkError::DuplicateMessage)
        );
    }

    #[test]
    fn rejects_invalid_envelope_before_recording_id() {
        let mut ingress = NetworkIngress::new();
        let mut envelope = valid_envelope([1; 16]);
        envelope.hop_limit = 0;

        assert_eq!(
            ingress.accept(envelope, 1000),
            Err(NetworkError::InvalidHopLimit)
        );

        assert_eq!(ingress.replay_entries(), 0);
    }

    #[test]
    fn rejects_expired_envelope_before_recording_id() {
        let mut ingress = NetworkIngress::new();
        let mut envelope = valid_envelope([1; 16]);
        envelope.expires_at = 1000;

        assert_eq!(
            ingress.accept(envelope, 1000),
            Err(NetworkError::ExpiredMessage)
        );

        assert_eq!(ingress.replay_entries(), 0);
    }

    #[test]
    fn rejects_message_when_replay_cache_is_full() {
        let mut ingress = NetworkIngress::with_replay_capacity(1);

        assert!(ingress.accept(valid_envelope([1; 16]), 1000).is_ok());

        assert_eq!(
            ingress.accept(valid_envelope([2; 16]), 1000),
            Err(NetworkError::ReplayCacheFull)
        );
    }
}
