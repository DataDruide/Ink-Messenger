use std::collections::HashMap;

use crate::NetworkError;

pub const MAX_REPLAY_ENTRIES: usize = 100_000;

#[derive(Debug)]
pub struct ReplayGuard {
    entries: HashMap<[u8; 16], u64>,
    capacity: usize,
}

impl Default for ReplayGuard {
    fn default() -> Self {
        Self::new(MAX_REPLAY_ENTRIES)
    }
}

impl ReplayGuard {
    pub fn new(capacity: usize) -> Self {
        Self {
            entries: HashMap::new(),
            capacity,
        }
    }

    /// Records a message ID exactly once until its expiration.
    ///
    /// Expired entries are removed before checking capacity.
    /// Live entries are never evicted to make room.
    pub fn check_and_record(
        &mut self,
        message_id: [u8; 16],
        expires_at: u64,
        now: u64,
    ) -> Result<(), NetworkError> {
        if expires_at <= now {
            return Err(NetworkError::ExpiredMessage);
        }

        self.entries.retain(|_, expiry| *expiry > now);

        if self.entries.contains_key(&message_id) {
            return Err(NetworkError::DuplicateMessage);
        }

        if self.entries.len() >= self.capacity {
            return Err(NetworkError::ReplayCacheFull);
        }

        self.entries.insert(message_id, expires_at);
        Ok(())
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_message_once() {
        let mut guard = ReplayGuard::new(10);

        assert!(guard.check_and_record([1; 16], 200, 100).is_ok());
        assert_eq!(guard.len(), 1);
    }

    #[test]
    fn rejects_duplicate_message() {
        let mut guard = ReplayGuard::new(10);

        guard.check_and_record([1; 16], 200, 100).unwrap();

        assert_eq!(
            guard.check_and_record([1; 16], 200, 101),
            Err(NetworkError::DuplicateMessage)
        );
    }

    #[test]
    fn removes_expired_entries() {
        let mut guard = ReplayGuard::new(1);

        guard.check_and_record([1; 16], 110, 100).unwrap();

        assert!(guard.check_and_record([2; 16], 200, 110).is_ok());
        assert_eq!(guard.len(), 1);
    }

    #[test]
    fn does_not_evict_live_entries_when_full() {
        let mut guard = ReplayGuard::new(1);

        guard.check_and_record([1; 16], 200, 100).unwrap();

        assert_eq!(
            guard.check_and_record([2; 16], 200, 100),
            Err(NetworkError::ReplayCacheFull)
        );

        assert_eq!(
            guard.check_and_record([1; 16], 200, 100),
            Err(NetworkError::DuplicateMessage)
        );
    }

    #[test]
    fn rejects_already_expired_message() {
        let mut guard = ReplayGuard::new(10);

        assert_eq!(
            guard.check_and_record([1; 16], 100, 100),
            Err(NetworkError::ExpiredMessage)
        );
    }

    #[test]
    fn zero_capacity_rejects_messages() {
        let mut guard = ReplayGuard::new(0);

        assert_eq!(
            guard.check_and_record([1; 16], 200, 100),
            Err(NetworkError::ReplayCacheFull)
        );
    }
}
