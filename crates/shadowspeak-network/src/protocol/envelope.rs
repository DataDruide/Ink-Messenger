use crate::NetworkError;

pub const PROTOCOL_VERSION: u16 = 1;
pub const MAX_ENVELOPE_FRAME_BYTES: usize = 64 * 1024;
pub const MAX_HOP_LIMIT: u8 = 8;
pub const MAX_TTL_SECONDS: u64 = 3600;

const FRAME_MAGIC: &[u8; 4] = b"SSN1";
const HEADER_LEN: usize = 67;

/// Maximum payload that keeps the complete encoded frame within the relay limit.
pub const MAX_ENVELOPE_PAYLOAD: usize = MAX_ENVELOPE_FRAME_BYTES - HEADER_LEN;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetworkEnvelope {
    pub protocol_version: u16,
    pub message_id: [u8; 16],
    pub destination: [u8; 32],
    pub hop_limit: u8,
    pub expires_at: u64,
    pub payload: Vec<u8>,
}

impl NetworkEnvelope {
    pub fn validate(&self, now_unix_seconds: u64) -> Result<(), NetworkError> {
        if self.protocol_version != PROTOCOL_VERSION {
            return Err(NetworkError::UnsupportedProtocolVersion);
        }

        if self.payload.is_empty() {
            return Err(NetworkError::EmptyPayload);
        }

        if self.payload.len() > MAX_ENVELOPE_PAYLOAD {
            return Err(NetworkError::PayloadTooLarge);
        }

        if self.hop_limit == 0 || self.hop_limit > MAX_HOP_LIMIT {
            return Err(NetworkError::InvalidHopLimit);
        }

        if self.expires_at <= now_unix_seconds {
            return Err(NetworkError::ExpiredMessage);
        }

        if self.expires_at - now_unix_seconds > MAX_TTL_SECONDS {
            return Err(NetworkError::ExpirationTooFarInFuture);
        }

        Ok(())
    }

    /// Encodes an envelope into the canonical SSN1 wire format.
    pub fn encode(&self, now_unix_seconds: u64) -> Result<Vec<u8>, NetworkError> {
        self.validate(now_unix_seconds)?;

        let payload_len =
            u32::try_from(self.payload.len()).map_err(|_| NetworkError::PayloadTooLarge)?;

        let mut frame = Vec::with_capacity(HEADER_LEN + self.payload.len());

        frame.extend_from_slice(FRAME_MAGIC);
        frame.extend_from_slice(&self.protocol_version.to_be_bytes());
        frame.extend_from_slice(&self.message_id);
        frame.extend_from_slice(&self.destination);
        frame.push(self.hop_limit);
        frame.extend_from_slice(&self.expires_at.to_be_bytes());
        frame.extend_from_slice(&payload_len.to_be_bytes());
        frame.extend_from_slice(&self.payload);

        Ok(frame)
    }

    /// Decodes a frame only after checking its fixed header and declared size.
    pub fn decode(frame: &[u8], now_unix_seconds: u64) -> Result<Self, NetworkError> {
        if frame.len() < HEADER_LEN {
            return Err(NetworkError::InvalidEncoding);
        }

        if &frame[0..4] != FRAME_MAGIC {
            return Err(NetworkError::InvalidMagic);
        }

        let protocol_version = u16::from_be_bytes(frame[4..6].try_into().unwrap());

        if protocol_version != PROTOCOL_VERSION {
            return Err(NetworkError::UnsupportedProtocolVersion);
        }

        let message_id = frame[6..22]
            .try_into()
            .map_err(|_| NetworkError::InvalidEncoding)?;

        let destination = frame[22..54]
            .try_into()
            .map_err(|_| NetworkError::InvalidEncoding)?;

        let hop_limit = frame[54];

        let expires_at = u64::from_be_bytes(frame[55..63].try_into().unwrap());

        let payload_len = u32::from_be_bytes(frame[63..67].try_into().unwrap()) as usize;

        if payload_len > MAX_ENVELOPE_PAYLOAD {
            return Err(NetworkError::PayloadTooLarge);
        }

        let expected_len = HEADER_LEN
            .checked_add(payload_len)
            .ok_or(NetworkError::InvalidEncoding)?;

        if frame.len() != expected_len {
            return Err(NetworkError::InvalidEncoding);
        }

        let envelope = Self {
            protocol_version,
            message_id,
            destination,
            hop_limit,
            expires_at,
            payload: frame[HEADER_LEN..].to_vec(),
        };

        envelope.validate(now_unix_seconds)?;
        Ok(envelope)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn valid_envelope() -> NetworkEnvelope {
        NetworkEnvelope {
            protocol_version: PROTOCOL_VERSION,
            message_id: [1; 16],
            destination: [2; 32],
            hop_limit: 4,
            expires_at: 1600,
            payload: vec![42; 32],
        }
    }

    #[test]
    fn accepts_valid_envelope() {
        assert!(valid_envelope().validate(1000).is_ok());
    }

    #[test]
    fn roundtrips_binary_frame() {
        let original = valid_envelope();
        let encoded = original.encode(1000).unwrap();
        let decoded = NetworkEnvelope::decode(&encoded, 1000).unwrap();

        assert_eq!(decoded, original);
    }

    #[test]
    fn rejects_invalid_magic() {
        let mut frame = valid_envelope().encode(1000).unwrap();
        frame[0] = b'X';

        assert_eq!(
            NetworkEnvelope::decode(&frame, 1000),
            Err(NetworkError::InvalidMagic)
        );
    }

    #[test]
    fn rejects_truncated_frame() {
        let mut frame = valid_envelope().encode(1000).unwrap();
        frame.pop();

        assert_eq!(
            NetworkEnvelope::decode(&frame, 1000),
            Err(NetworkError::InvalidEncoding)
        );
    }

    #[test]
    fn rejects_trailing_bytes() {
        let mut frame = valid_envelope().encode(1000).unwrap();
        frame.push(0);

        assert_eq!(
            NetworkEnvelope::decode(&frame, 1000),
            Err(NetworkError::InvalidEncoding)
        );
    }

    #[test]
    fn rejects_unsupported_version() {
        let mut envelope = valid_envelope();
        envelope.protocol_version = 99;

        assert_eq!(
            envelope.validate(1000),
            Err(NetworkError::UnsupportedProtocolVersion)
        );
    }

    #[test]
    fn rejects_empty_payload() {
        let mut envelope = valid_envelope();
        envelope.payload.clear();

        assert_eq!(envelope.validate(1000), Err(NetworkError::EmptyPayload));
    }

    #[test]
    fn maximum_payload_encodes_to_relay_frame_limit() {
        let mut envelope = valid_envelope();
        envelope.payload = vec![42; MAX_ENVELOPE_PAYLOAD];

        let encoded = envelope.encode(1000).unwrap();

        assert_eq!(encoded.len(), MAX_ENVELOPE_FRAME_BYTES);
        assert_eq!(NetworkEnvelope::decode(&encoded, 1000).unwrap(), envelope);
    }

    #[test]
    fn rejects_oversized_payload() {
        let mut envelope = valid_envelope();
        envelope.payload = vec![0; MAX_ENVELOPE_PAYLOAD + 1];

        assert_eq!(envelope.validate(1000), Err(NetworkError::PayloadTooLarge));
    }

    #[test]
    fn rejects_invalid_hop_limit() {
        let mut envelope = valid_envelope();
        envelope.hop_limit = 0;

        assert_eq!(envelope.validate(1000), Err(NetworkError::InvalidHopLimit));

        envelope.hop_limit = MAX_HOP_LIMIT + 1;

        assert_eq!(envelope.validate(1000), Err(NetworkError::InvalidHopLimit));
    }

    #[test]
    fn rejects_expired_message() {
        let mut envelope = valid_envelope();
        envelope.expires_at = 1000;

        assert_eq!(envelope.validate(1000), Err(NetworkError::ExpiredMessage));
    }

    #[test]
    fn rejects_ttl_above_limit() {
        let mut envelope = valid_envelope();
        envelope.expires_at = 1000 + MAX_TTL_SECONDS + 1;

        assert_eq!(
            envelope.validate(1000),
            Err(NetworkError::ExpirationTooFarInFuture)
        );
    }
}
