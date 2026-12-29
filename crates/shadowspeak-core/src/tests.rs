use std::env;
use std::fs;
use std::time::{SystemTime, UNIX_EPOCH};

use crate::crypto::{
    decrypt_aead, encrypt_aead, rotate_key, HybridHandshakeMessage, HybridKeypair,
};
use crate::vault::{SecureVault, UnlockOutcome, VaultStatus};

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
fn proof_real_pin_unlocks_and_fake_pin_preserves_vault() {
    let dir = temp_dir("pin_flow");
    let vault = SecureVault::new(&dir);

    vault
        .init("1234", "9999", b"geheime-session-daten")
        .unwrap();

    assert!(vault.unlock("0000").is_err());
    assert!(vault.exists());

    let outcome = vault.unlock("1234").unwrap();
    match outcome {
        UnlockOutcome::UnlockedReal(payload) => {
            assert_eq!(payload.as_slice(), b"geheime-session-daten");
        }
        UnlockOutcome::DecoyTriggered => {
            panic!("Echter PIN wurde fälschlich als Decoy erkannt.");
        }
    }

    let decoy = vault.unlock("9999").unwrap();
    assert!(matches!(decoy, UnlockOutcome::DecoyTriggered));
    assert!(vault.exists(), "Decoy-PIN darf den Vault nicht löschen.");

    match vault.unlock("1234").unwrap() {
        UnlockOutcome::UnlockedReal(payload) => {
            assert_eq!(payload.as_slice(), b"geheime-session-daten");
        }
        UnlockOutcome::DecoyTriggered => {
            panic!("Echter PIN wurde nach Decoy-Erkennung nicht akzeptiert.");
        }
    }

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn proof_inactivity_threshold_does_not_delete_vault() {
    let dir = temp_dir("inactivity");
    let vault = SecureVault::new(&dir);
    vault.init("1234", "9999", b"daten").unwrap();

    assert!(!SecureVault::inactivity_limit_reached(345_599, 345_600));
    assert!(vault.exists());

    assert!(SecureVault::inactivity_limit_reached(345_600, 345_600));
    assert!(vault.exists());

    assert!(SecureVault::inactivity_limit_reached(400_000, 345_600));
    assert!(vault.exists());

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn hybrid_rejects_non_contributory_x25519_public_key() {
    let peer = HybridKeypair::generate();
    let mut bundle = peer.public_bundle();
    bundle.x25519_public = [0u8; 32];

    let result = HybridKeypair::encapsulate_to(&bundle);

    assert!(matches!(
        result,
        Err(crate::crypto::CryptoError::InvalidInput)
    ));
}

#[test]
fn hybrid_rejects_non_contributory_ephemeral_key() {
    let peer = HybridKeypair::generate();
    let (mut message, _) = HybridKeypair::encapsulate_to(&peer.public_bundle()).unwrap();

    message.x25519_ephemeral_public = [0u8; 32];

    let result = peer.decapsulate_from(&message);

    assert!(matches!(
        result,
        Err(crate::crypto::CryptoError::InvalidInput)
    ));
}

#[test]
fn hybrid_encapsulate_resets_output_length_on_invalid_input() {
    let peer_bundle = [0u8; 1600];
    let mut handshake_output = [0u8; 1600];
    let mut session_output = [0u8; 32];
    let mut handshake_len_output = 77u32;

    let result = unsafe {
        crate::shadowspeak_hybrid_encapsulate(
            peer_bundle.as_ptr(),
            1599,
            handshake_output.as_mut_ptr(),
            handshake_output.len() as u32,
            session_output.as_mut_ptr(),
            session_output.len() as u32,
            &mut handshake_len_output,
        )
    };

    assert_eq!(result, 0);
    assert_eq!(handshake_len_output, 0);
}

#[test]
fn hybrid_handshake_rejects_non_contributory_x25519_keys() {
    let bob = HybridKeypair::generate();

    let mut invalid_peer_bundle = bob.public_bundle();
    invalid_peer_bundle.x25519_public = [0u8; 32];

    assert!(
        HybridKeypair::encapsulate_to(&invalid_peer_bundle).is_err(),
        "Encapsulation muss einen nicht beitragenden X25519-Key ablehnen."
    );

    let invalid_message = HybridHandshakeMessage {
        x25519_ephemeral_public: [0u8; 32],
        pq_ciphertext: vec![0u8; 1568],
    };

    assert!(
        bob.decapsulate_from(&invalid_message).is_err(),
        "Decapsulation muss einen nicht beitragenden X25519-Key ablehnen."
    );
}

#[test]
fn vault_legacy_migration_preserves_payload_and_contacts() {
    let dir = temp_dir("legacy_migration");
    let vault = SecureVault::new(&dir);
    let expected_payload = b"wichtige legacy sitzungsdaten";

    vault
        .init_legacy_for_test("1234", "9999", expected_payload)
        .unwrap();

    let contacts_dir = dir.join("real_mode");
    fs::create_dir_all(&contacts_dir).unwrap();

    let contacts_file = contacts_dir.join("contacts.enc");
    fs::write(&contacts_file, b"verschluesselte kontakte").unwrap();

    assert_eq!(vault.status(), VaultStatus::Legacy);

    vault.migrate_legacy("1234", "9999").unwrap();

    assert_eq!(vault.status(), VaultStatus::V2);
    assert!(vault.exists());
    assert!(contacts_file.exists());
    assert_eq!(
        fs::read(&contacts_file).unwrap(),
        b"verschluesselte kontakte"
    );

    let real_result = vault.unlock("1234").unwrap();

    match real_result {
        UnlockOutcome::UnlockedReal(payload) => {
            assert_eq!(payload.as_slice(), expected_payload);
        }
        UnlockOutcome::DecoyTriggered => {
            panic!("Migration hat den echten PIN als Decoy behandelt.");
        }
    }

    let fake_result = vault.unlock("9999").unwrap();
    assert!(matches!(fake_result, UnlockOutcome::DecoyTriggered));
    assert!(
        vault.exists(),
        "Decoy-PIN darf den migrierten Vault nicht löschen."
    );
    assert!(
        contacts_file.exists(),
        "Kontaktdaten müssen erhalten bleiben."
    );

    match vault.unlock("1234").unwrap() {
        UnlockOutcome::UnlockedReal(payload) => {
            assert_eq!(payload.as_slice(), expected_payload);
        }
        UnlockOutcome::DecoyTriggered => {
            panic!("Echter PIN wurde nach Decoy-Erkennung nicht akzeptiert.");
        }
    }

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn vault_legacy_migration_wrong_real_pin_preserves_legacy_vault() {
    let dir = temp_dir("legacy_wrong_real");
    let vault = SecureVault::new(&dir);

    vault
        .init_legacy_for_test("1234", "9999", b"legacy daten")
        .unwrap();

    let result = vault.migrate_legacy("0000", "9999");

    assert!(result.is_err());
    assert_eq!(vault.status(), VaultStatus::Legacy);
    assert!(vault.exists());

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn vault_legacy_migration_wrong_fake_pin_preserves_legacy_vault() {
    let dir = temp_dir("legacy_wrong_fake");
    let vault = SecureVault::new(&dir);

    vault
        .init_legacy_for_test("1234", "9999", b"legacy daten")
        .unwrap();

    let result = vault.migrate_legacy("1234", "0000");

    assert!(result.is_err());
    assert_eq!(vault.status(), VaultStatus::Legacy);
    assert!(vault.exists());

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn device_identity_is_domain_separated_and_verifiable() {
    use ed25519_dalek::{Signer, Verifier};

    let seed = [0x42u8; 32];

    let signing_key = crate::crypto::derive_device_signing_key(&seed).unwrap();

    let public_key = signing_key.verifying_key();
    let message = b"shadowspeak-device-enrollment-v1";

    let signature = signing_key.sign(message);

    assert!(public_key.verify(message, &signature).is_ok());

    let tampered_message = b"shadowspeak-device-enrollment-v2";
    assert!(public_key.verify(tampered_message, &signature).is_err());

    let other_seed = [0x43u8; 32];
    let other_key = crate::crypto::derive_device_signing_key(&other_seed).unwrap();

    assert_ne!(public_key.to_bytes(), other_key.verifying_key().to_bytes());

    assert!(crate::crypto::derive_device_signing_key(&[0u8; 31]).is_err());
}
