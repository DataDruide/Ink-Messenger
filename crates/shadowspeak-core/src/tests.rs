use std::env;
use std::fs;
use std::time::{SystemTime, UNIX_EPOCH};

use crate::crypto::{decrypt_aead, encrypt_aead, rotate_key, HybridKeypair};
use crate::vault::{SecureVault, UnlockOutcome};

fn temp_dir(prefix: &str) -> std::path::PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let dir = env::temp_dir().join(format!("shadowspeak_{prefix}_{nanos}"));
    fs::create_dir_all(&dir).unwrap();
    dir
}

#[test]
fn proof_hybrid_handshake_and_key_rotation() {
    let _ = HybridKeypair::generate();
    let bob = HybridKeypair::generate();

    let (msg, mut alice_key) = HybridKeypair::encapsulate_to(&bob.public_bundle()).unwrap();
    let mut bob_key = bob.decapsulate_from(&msg).unwrap();

    assert_eq!(alice_key.0, bob_key.0);

    let ct1 = encrypt_aead(&alice_key, b"chan-1", b"Nachricht 1").unwrap();
    let pt1 = decrypt_aead(&bob_key, b"chan-1", &ct1).unwrap();
    assert_eq!(pt1, b"Nachricht 1");

    assert!(decrypt_aead(&bob_key, b"chan-TAMPERED", &ct1).is_err());

    rotate_key(&mut alice_key).unwrap();
    rotate_key(&mut bob_key).unwrap();
    assert_eq!(alice_key.0, bob_key.0);

    let ct2 = encrypt_aead(&alice_key, b"chan-1", b"Nachricht 2 nach Rotation").unwrap();
    let pt2 = decrypt_aead(&bob_key, b"chan-1", &ct2).unwrap();
    assert_eq!(pt2, b"Nachricht 2 nach Rotation");
}

#[test]
fn proof_real_pin_unlocks_and_fake_pin_shreds() {
    let dir = temp_dir("pin_flow");
    let vault = SecureVault::new(&dir);

    vault.init("1234", "9999", b"geheime-session-daten").unwrap();

    assert!(vault.unlock("0000").is_err());
    assert!(vault.exists());

    let outcome = vault.unlock("1234").unwrap();
    assert_eq!(
        outcome,
        UnlockOutcome::UnlockedReal(b"geheime-session-daten".to_vec())
    );

    let decoy = vault.unlock("9999").unwrap();
    assert_eq!(decoy, UnlockOutcome::DecoyTriggered);
    assert!(!vault.exists());

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn proof_inactivity_kill_after_threshold() {
    let dir = temp_dir("inactivity");
    let vault = SecureVault::new(&dir);
    vault.init("1234", "9999", b"daten").unwrap();

    let killed_early = vault.enforce_inactivity_kill(345_599, 345_600).unwrap();
    assert!(!killed_early);
    assert!(vault.exists());

    let killed_now = vault.enforce_inactivity_kill(345_600, 345_600).unwrap();
    assert!(killed_now);
    assert!(!vault.exists());

    let _ = fs::remove_dir_all(&dir);
}
