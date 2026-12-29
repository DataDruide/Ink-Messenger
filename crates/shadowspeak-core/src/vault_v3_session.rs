use std::collections::HashMap;
use std::sync::{Mutex, MutexGuard, OnceLock};

use chacha20poly1305::{
    aead::{Aead, Payload},
    ChaCha20Poly1305, KeyInit, Nonce,
};
use rand_core::{OsRng, RngCore};
use thiserror::Error;
use zeroize::Zeroizing;

use crate::vault_v3::{derive_v3_subkey, VaultV3Error, VaultV3SessionMaterial};

const HANDLE_LEN: usize = 16;
const NONCE_LEN: usize = 12;
const TAG_LEN: usize = 16;
const MAX_SESSION_DATA_BYTES: usize = 16 * 1024 * 1024;

pub(crate) type VaultSessionHandle = [u8; HANDLE_LEN];

#[derive(Clone, Copy)]
pub(crate) enum VaultV3DataDomain {
    Contacts,
    Groups,
    Profile,
}

impl VaultV3DataDomain {
    fn as_str(self) -> &'static str {
        match self {
            Self::Contacts => "contacts",
            Self::Groups => "groups",
            Self::Profile => "profile",
        }
    }
}

#[derive(Debug, Error)]
pub(crate) enum VaultSessionError {
    #[error("session not found")]
    InvalidHandle,
    #[error("active sessions prevent this operation")]
    ActiveSessions,
    #[error("session registry was poisoned and has been cleared")]
    RegistryPoisoned,
    #[error("cryptographic operation failed")]
    Crypto,
    #[error("invalid encrypted data")]
    InvalidData,
    #[error("key derivation failed")]
    KeyDerivation,
}

impl From<VaultV3Error> for VaultSessionError {
    fn from(_: VaultV3Error) -> Self {
        Self::KeyDerivation
    }
}

struct VaultSession {
    dek: Zeroizing<[u8; 32]>,
    payload: Zeroizing<Vec<u8>>,
    vault_id: [u8; 16],
}

static REGISTRY: OnceLock<Mutex<HashMap<VaultSessionHandle, VaultSession>>> = OnceLock::new();

fn registry() -> &'static Mutex<HashMap<VaultSessionHandle, VaultSession>> {
    REGISTRY.get_or_init(|| Mutex::new(HashMap::new()))
}

fn lock_registry(
) -> Result<MutexGuard<'static, HashMap<VaultSessionHandle, VaultSession>>, VaultSessionError> {
    let mutex = registry();

    match mutex.lock() {
        Ok(guard) => Ok(guard),
        Err(poisoned) => {
            let mut guard = poisoned.into_inner();
            guard.clear();
            mutex.clear_poison();
            Err(VaultSessionError::RegistryPoisoned)
        }
    }
}

/// Führt eine Operation nur mit einer aktiven Session aus.
///
/// Die Registry-Sperre bleibt während der gesamten Operation bestehen.
/// Dadurch kann invalidate_all() die Session nicht entfernen, während
/// eine geschützte native Dateioperation noch läuft.
///
/// Das Closure darf keine Funktion aufrufen, die selbst lock_registry()
/// verwendet, da dies zu einem Deadlock führen würde.
pub(crate) fn with_active_session<T>(
    handle: &VaultSessionHandle,
    operation: impl FnOnce() -> T,
) -> Result<T, VaultSessionError> {
    let sessions = lock_registry()?;

    if !sessions.contains_key(handle) {
        return Err(VaultSessionError::InvalidHandle);
    }

    let result = operation();

    drop(sessions);

    Ok(result)
}

/// Führt eine exklusive Operation nur aus, wenn keine V3-Session aktiv ist.
///
/// Die Registry-Sperre bleibt während der gesamten Operation bestehen.
/// Dadurch können weder neue Sessions registriert noch bestehende Sessions
/// parallel verändert werden, während beispielsweise ein Panic-Wipe läuft.
pub(crate) fn with_no_active_sessions<T>(
    operation: impl FnOnce() -> T,
) -> Result<T, VaultSessionError> {
    let sessions = lock_registry()?;

    if !sessions.is_empty() {
        return Err(VaultSessionError::ActiveSessions);
    }

    let result = operation();

    drop(sessions);

    Ok(result)
}

/// Invalidiert alle Sessions und hält die Registry während der
/// anschließenden exklusiven Operation gesperrt.
///
/// Das Leeren gibt DEKs und entschlüsselte Payloads frei.
/// Während operation läuft, können weder neue Sessions registriert
/// noch andere Session-Operationen ausgeführt werden.
pub(crate) fn invalidate_all_and<T>(operation: impl FnOnce() -> T) -> Result<T, VaultSessionError> {
    let mut sessions = lock_registry()?;
    sessions.clear();

    let result = operation();

    drop(sessions);
    Ok(result)
}

pub(crate) fn register(
    material: VaultV3SessionMaterial,
) -> Result<VaultSessionHandle, VaultSessionError> {
    let mut sessions = lock_registry()?;

    loop {
        let mut handle = [0u8; HANDLE_LEN];
        OsRng.fill_bytes(&mut handle);

        if handle.iter().all(|byte| *byte == 0) || sessions.contains_key(&handle) {
            continue;
        }

        sessions.insert(
            handle,
            VaultSession {
                dek: material.dek,
                payload: material.payload,
                vault_id: material.vault_id,
            },
        );

        return Ok(handle);
    }
}

pub(crate) fn read_payload(
    handle: &VaultSessionHandle,
) -> Result<Zeroizing<Vec<u8>>, VaultSessionError> {
    let sessions = lock_registry()?;
    let session = sessions
        .get(handle)
        .ok_or(VaultSessionError::InvalidHandle)?;

    Ok(Zeroizing::new(session.payload.to_vec()))
}

pub(crate) fn encrypt(
    handle: &VaultSessionHandle,
    domain: VaultV3DataDomain,
    plaintext: &[u8],
) -> Result<Vec<u8>, VaultSessionError> {
    if plaintext.len() > MAX_SESSION_DATA_BYTES {
        return Err(VaultSessionError::InvalidData);
    }

    let sessions = lock_registry()?;
    let session = sessions
        .get(handle)
        .ok_or(VaultSessionError::InvalidHandle)?;

    let key = derive_v3_subkey(&session.dek, domain.as_str())?;
    let cipher =
        ChaCha20Poly1305::new_from_slice(&key[..]).map_err(|_| VaultSessionError::Crypto)?;

    let mut nonce = [0u8; NONCE_LEN];
    OsRng.fill_bytes(&mut nonce);

    let mut aad = b"shadowspeak-v3-session-data:".to_vec();
    aad.extend_from_slice(domain.as_str().as_bytes());
    aad.extend_from_slice(&session.vault_id);

    let ciphertext = cipher
        .encrypt(
            Nonce::from_slice(&nonce),
            Payload {
                msg: plaintext,
                aad: &aad,
            },
        )
        .map_err(|_| VaultSessionError::Crypto)?;

    let mut output = Vec::with_capacity(NONCE_LEN + ciphertext.len());
    output.extend_from_slice(&nonce);
    output.extend_from_slice(&ciphertext);

    Ok(output)
}

pub(crate) fn decrypt(
    handle: &VaultSessionHandle,
    domain: VaultV3DataDomain,
    encrypted: &[u8],
) -> Result<Zeroizing<Vec<u8>>, VaultSessionError> {
    if encrypted.len() < NONCE_LEN + TAG_LEN
        || encrypted.len() > MAX_SESSION_DATA_BYTES + NONCE_LEN + TAG_LEN
    {
        return Err(VaultSessionError::InvalidData);
    }

    let sessions = lock_registry()?;
    let session = sessions
        .get(handle)
        .ok_or(VaultSessionError::InvalidHandle)?;

    let key = derive_v3_subkey(&session.dek, domain.as_str())?;
    let cipher =
        ChaCha20Poly1305::new_from_slice(&key[..]).map_err(|_| VaultSessionError::Crypto)?;

    let nonce = &encrypted[..NONCE_LEN];
    let ciphertext = &encrypted[NONCE_LEN..];

    let mut aad = b"shadowspeak-v3-session-data:".to_vec();
    aad.extend_from_slice(domain.as_str().as_bytes());
    aad.extend_from_slice(&session.vault_id);

    let plaintext = cipher
        .decrypt(
            Nonce::from_slice(nonce),
            Payload {
                msg: ciphertext,
                aad: &aad,
            },
        )
        .map_err(|_| VaultSessionError::Crypto)?;

    Ok(Zeroizing::new(plaintext))
}

pub(crate) fn close(handle: &VaultSessionHandle) -> Result<(), VaultSessionError> {
    let mut sessions = lock_registry()?;
    sessions
        .remove(handle)
        .map(|_| ())
        .ok_or(VaultSessionError::InvalidHandle)
}

pub(crate) fn invalidate_all() -> Result<(), VaultSessionError> {
    let mut sessions = lock_registry()?;
    sessions.clear();
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::panic::{catch_unwind, AssertUnwindSafe};
    use std::sync::mpsc;
    use std::thread;
    use std::time::Duration;

    static TEST_LOCK: Mutex<()> = Mutex::new(());

    fn serial_test_guard() -> std::sync::MutexGuard<'static, ()> {
        TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn test_material() -> VaultV3SessionMaterial {
        VaultV3SessionMaterial {
            dek: Zeroizing::new([42u8; 32]),
            payload: Zeroizing::new(b"vault payload".to_vec()),
            vault_id: [7u8; 16],
        }
    }

    #[test]
    fn with_active_session_allows_active_handle() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();

        let result = with_active_session(&handle, || 42).unwrap();

        assert_eq!(result, 42);
        close(&handle).unwrap();
    }

    #[test]
    fn with_active_session_rejects_closed_handle() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();
        close(&handle).unwrap();

        assert!(matches!(
            with_active_session(&handle, || ()),
            Err(VaultSessionError::InvalidHandle)
        ));
    }

    #[test]
    fn invalidate_all_and_clears_sessions_before_operation() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();

        let result = invalidate_all_and(|| 42).unwrap();

        assert_eq!(result, 42);
        assert!(matches!(
            read_payload(&handle),
            Err(VaultSessionError::InvalidHandle)
        ));
    }

    #[test]
    fn exclusive_operation_rejects_active_sessions() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();
        let operation_called = std::sync::atomic::AtomicBool::new(false);

        let result = with_no_active_sessions(|| {
            operation_called.store(true, std::sync::atomic::Ordering::SeqCst);
        });

        assert!(
            matches!(result, Err(VaultSessionError::ActiveSessions)),
            "Exklusive Operation hätte aktive Sessions ablehnen müssen."
        );
        assert!(
            !operation_called.load(std::sync::atomic::Ordering::SeqCst),
            "Die exklusive Operation wurde trotz aktiver Session ausgeführt."
        );

        close(&handle).unwrap();
    }

    #[test]
    fn exclusive_operation_blocks_new_session_registration() {
        let _serial = serial_test_guard();

        let (entered_tx, entered_rx) = mpsc::channel();
        let (release_tx, release_rx) = mpsc::channel();
        let (registration_started_tx, registration_started_rx) = mpsc::channel();
        let (registration_done_tx, registration_done_rx) = mpsc::channel();

        let operation_thread = thread::spawn(move || {
            with_no_active_sessions(|| {
                entered_tx.send(()).unwrap();
                release_rx.recv().unwrap();
            })
        });

        entered_rx
            .recv_timeout(Duration::from_secs(2))
            .expect("Exklusive Operation wurde nicht gestartet.");

        let registration_thread = thread::spawn(move || {
            registration_started_tx.send(()).unwrap();
            let result = register(test_material());
            registration_done_tx.send(result).unwrap();
        });

        registration_started_rx
            .recv_timeout(Duration::from_secs(2))
            .expect("Registrierungsversuch wurde nicht gestartet.");

        assert!(
            registration_done_rx
                .recv_timeout(Duration::from_millis(100))
                .is_err(),
            "Neue Session wurde registriert, obwohl die exklusive Operation lief."
        );

        release_tx.send(()).unwrap();

        let handle = registration_done_rx
            .recv_timeout(Duration::from_secs(2))
            .expect("Registrierung wurde nach Freigabe nicht abgeschlossen.")
            .expect("Session-Registrierung ist fehlgeschlagen.");

        assert!(
            operation_thread.join().unwrap().is_ok(),
            "Exklusive Operation ist fehlgeschlagen."
        );
        registration_thread.join().unwrap();

        close(&handle).unwrap();
    }

    #[test]
    fn invalidation_waits_for_active_protected_operation() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();

        let (entered_tx, entered_rx) = mpsc::channel();
        let (release_tx, release_rx) = mpsc::channel();
        let (operation_done_tx, operation_done_rx) = mpsc::channel();
        let (invalidation_done_tx, invalidation_done_rx) = mpsc::channel();

        let operation_handle = handle;

        let operation_thread = thread::spawn(move || {
            let result = with_active_session(&operation_handle, || {
                entered_tx.send(()).unwrap();
                release_rx.recv().unwrap();
            });

            operation_done_tx.send(result.is_ok()).unwrap();
        });

        entered_rx
            .recv_timeout(Duration::from_secs(2))
            .expect("Geschützte Operation wurde nicht gestartet.");

        let invalidation_thread = thread::spawn(move || {
            let result = invalidate_all();
            invalidation_done_tx.send(result.is_ok()).unwrap();
        });

        // Solange die geschützte Operation läuft, darf die Invalidierung
        // die Registry-Sperre nicht erhalten.
        assert!(
            invalidation_done_rx
                .recv_timeout(Duration::from_millis(100))
                .is_err(),
            "Invalidierung lief trotz aktiver geschützter Operation durch."
        );

        release_tx.send(()).unwrap();

        assert!(
            operation_done_rx
                .recv_timeout(Duration::from_secs(2))
                .expect("Geschützte Operation wurde nicht beendet."),
            "Geschützte Operation ist fehlgeschlagen."
        );

        assert!(
            invalidation_done_rx
                .recv_timeout(Duration::from_secs(2))
                .expect("Invalidierung wurde nicht abgeschlossen."),
            "Session-Invalidierung ist fehlgeschlagen."
        );

        operation_thread.join().unwrap();
        invalidation_thread.join().unwrap();

        assert!(matches!(
            read_payload(&handle),
            Err(VaultSessionError::InvalidHandle)
        ));
    }

    #[test]
    fn session_encrypts_and_decrypts_without_exporting_key() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();

        let encrypted = encrypt(&handle, VaultV3DataDomain::Contacts, b"private contacts").unwrap();

        let decrypted = decrypt(&handle, VaultV3DataDomain::Contacts, &encrypted).unwrap();

        assert_eq!(&decrypted[..], b"private contacts");
        close(&handle).unwrap();
    }

    #[test]
    fn domains_are_separated() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();

        let encrypted =
            encrypt(&handle, VaultV3DataDomain::Contacts, b"domain-bound data").unwrap();

        assert!(matches!(
            decrypt(&handle, VaultV3DataDomain::Groups, &encrypted),
            Err(VaultSessionError::Crypto)
        ));

        close(&handle).unwrap();
    }

    #[test]
    fn closed_handles_are_rejected() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();
        close(&handle).unwrap();

        assert!(matches!(
            read_payload(&handle),
            Err(VaultSessionError::InvalidHandle)
        ));
    }

    #[test]
    fn global_invalidation_closes_all_sessions() {
        let _serial = serial_test_guard();
        let first = register(test_material()).unwrap();
        let second = register(test_material()).unwrap();

        invalidate_all().unwrap();

        assert!(matches!(
            read_payload(&first),
            Err(VaultSessionError::InvalidHandle)
        ));
        assert!(matches!(
            read_payload(&second),
            Err(VaultSessionError::InvalidHandle)
        ));
    }

    #[test]
    fn tampered_ciphertext_is_rejected() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();
        let mut encrypted = encrypt(&handle, VaultV3DataDomain::Groups, b"group secret").unwrap();

        let last = encrypted.len() - 1;
        encrypted[last] ^= 1;

        assert!(matches!(
            decrypt(&handle, VaultV3DataDomain::Groups, &encrypted),
            Err(VaultSessionError::Crypto)
        ));

        close(&handle).unwrap();
    }

    #[test]
    fn encrypt_rejects_data_above_limit() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();
        let oversized = vec![0u8; MAX_SESSION_DATA_BYTES + 1];

        assert!(matches!(
            encrypt(&handle, VaultV3DataDomain::Contacts, &oversized),
            Err(VaultSessionError::InvalidData)
        ));

        close(&handle).unwrap();
    }

    #[test]
    fn decrypt_rejects_ciphertext_above_limit() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();
        let oversized = vec![0u8; MAX_SESSION_DATA_BYTES + NONCE_LEN + TAG_LEN + 1];

        assert!(matches!(
            decrypt(&handle, VaultV3DataDomain::Contacts, &oversized),
            Err(VaultSessionError::InvalidData)
        ));

        close(&handle).unwrap();
    }

    #[test]
    fn poisoned_registry_is_cleared_and_rejected_once() {
        let _serial = serial_test_guard();
        let handle = register(test_material()).unwrap();

        let panic_result = catch_unwind(AssertUnwindSafe(|| {
            let _guard = registry().lock().unwrap();
            panic!("intentional registry poisoning test");
        }));

        assert!(panic_result.is_err());

        assert!(matches!(
            read_payload(&handle),
            Err(VaultSessionError::RegistryPoisoned)
        ));

        assert!(matches!(
            read_payload(&handle),
            Err(VaultSessionError::InvalidHandle)
        ));
    }
}
