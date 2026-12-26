use std::fmt;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NetworkError {
    UnsupportedProtocolVersion,
    EmptyPayload,
    PayloadTooLarge,
    InvalidHopLimit,
    ExpiredMessage,
    ExpirationTooFarInFuture,
    InvalidMagic,
    InvalidEncoding,
    DuplicateMessage,
    ReplayCacheFull,
}

impl fmt::Display for NetworkError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::UnsupportedProtocolVersion => write!(f, "unsupported protocol version"),
            Self::EmptyPayload => write!(f, "empty network payload"),
            Self::PayloadTooLarge => write!(f, "network payload exceeds maximum size"),
            Self::InvalidHopLimit => write!(f, "invalid network hop limit"),
            Self::ExpiredMessage => write!(f, "network message has expired"),
            Self::ExpirationTooFarInFuture => {
                write!(f, "network message expiration exceeds maximum TTL")
            }
            Self::InvalidMagic => write!(f, "invalid network frame magic"),
            Self::InvalidEncoding => write!(f, "invalid network frame encoding"),
            Self::DuplicateMessage => write!(f, "duplicate network message"),
            Self::ReplayCacheFull => write!(f, "replay cache is full"),
        }
    }
}

impl std::error::Error for NetworkError {}
