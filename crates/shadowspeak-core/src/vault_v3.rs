use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::{
    aead::{Aead, Payload},
    ChaCha20Poly1305, KeyInit, Nonce,
};
use hkdf::Hkdf;
use rand_core::{OsRng, RngCore};
use sha3::Sha3_256;
use thiserror::Error;
use zeroize::Zeroizing;

const MAGIC: &[u8; 8] = b"SHDWV003";
const VAULT_ID_LEN: usize = 16;
const SALT_LEN: usize = 16;
const NONCE_LEN: usize = 12;
const KEY_LEN: usize = 32;
const TAG_LEN: usize = 16;
const MAX_VAULT_PAYLOAD_BYTES: usize = 16 * 1024 * 1024;
const SLOT_CIPHERTEXT_LEN: usize = KEY_LEN + TAG_LEN;
const SLOT_LEN: usize = SALT_LEN + NONCE_LEN + SLOT_CIPHERTEXT_LEN;
const HEADER_LEN: usize = 8 + VAULT_ID_LEN + 2 * SLOT_LEN + NONCE_LEN;

const REAL_SLOT_AAD: &[u8] = b"shadowspeak-v3-real-dek-slot";
const DECOY_SLOT_AAD: &[u8] = b"shadowspeak-v3-decoy-marker-slot";
const DATA_AAD: &[u8] = b"shadowspeak-v3-vault-data";

const ARGON_MEMORY_KIB: u32 = 65_536;
const ARGON_ITERATIONS: u32 = 3;
const ARGON_LANES: u32 = 1;

fn bound_aad(domain: &[u8], vault_id: &[u8]) -> Vec<u8> {
    let mut aad = Vec::with_capacity(domain.len() + VAULT_ID_LEN);
    aad.extend_from_slice(domain);
    aad.extend_from_slice(vault_id);
    aad
}

#[derive(Debug, Error)]
pub enum VaultV3Error {
    #[error("invalid PIN configuration")]
    InvalidPin,
    #[error("invalid or unsupported V3 envelope")]
    InvalidEnvelope,
    #[error("key derivation failed")]
    KeyDerivation,
    #[error("cryptographic operation failed")]
    Crypto,
    #[error("invalid key material")]
    InvalidKeyMaterial,
}

#[derive(Debug)]
pub enum VaultV3Unlock {
    Real(Zeroizing<Vec<u8>>),
    DecoyTriggered,
}

/// Erstellt einen isolierten V3-Datensatz.
/// Diese Funktion verändert keine Dateien und keinen bestehenden Vault.
pub fn build_v3_blob(
    real_pin: &str,
    decoy_pin: &str,
    payload: &[u8],
) -> Result<Vec<u8>, VaultV3Error> {
    if real_pin.is_empty() || decoy_pin.is_empty() || real_pin == decoy_pin {
        return Err(VaultV3Error::InvalidPin);
    }

    if payload.len() > MAX_VAULT_PAYLOAD_BYTES {
        return Err(VaultV3Error::InvalidEnvelope);
    }

    let mut dek = Zeroizing::new([0u8; KEY_LEN]);
    let mut decoy_marker = Zeroizing::new([0u8; KEY_LEN]);
    OsRng.fill_bytes(&mut *dek);
    OsRng.fill_bytes(&mut *decoy_marker);

    let mut vault_id = [0u8; VAULT_ID_LEN];
    OsRng.fill_bytes(&mut vault_id);

    let real_aad = bound_aad(REAL_SLOT_AAD, &vault_id);
    let decoy_aad = bound_aad(DECOY_SLOT_AAD, &vault_id);
    let data_aad = bound_aad(DATA_AAD, &vault_id);

    let real_slot = build_slot(real_pin, &dek, &real_aad)?;
    let decoy_slot = build_slot(decoy_pin, &decoy_marker, &decoy_aad)?;

    let mut payload_nonce = [0u8; NONCE_LEN];
    OsRng.fill_bytes(&mut payload_nonce);

    let cipher = cipher_for(&dek)?;
    let encrypted_payload = cipher
        .encrypt(
            Nonce::from_slice(&payload_nonce),
            Payload {
                msg: payload,
                aad: &data_aad,
            },
        )
        .map_err(|_| VaultV3Error::Crypto)?;

    let mut blob = Vec::with_capacity(HEADER_LEN + encrypted_payload.len());
    blob.extend_from_slice(MAGIC);
    blob.extend_from_slice(&vault_id);
    blob.extend_from_slice(&real_slot);
    blob.extend_from_slice(&decoy_slot);
    blob.extend_from_slice(&payload_nonce);
    blob.extend_from_slice(&encrypted_payload);

    Ok(blob)
}

fn build_slot(pin: &str, secret: &[u8; KEY_LEN], aad: &[u8]) -> Result<Vec<u8>, VaultV3Error> {
    let mut salt = [0u8; SALT_LEN];
    let mut nonce = [0u8; NONCE_LEN];
    OsRng.fill_bytes(&mut salt);
    OsRng.fill_bytes(&mut nonce);

    let wrapping_key = derive_wrapping_key(pin, &salt)?;
    let cipher = cipher_for(&wrapping_key)?;

    let encrypted = cipher
        .encrypt(Nonce::from_slice(&nonce), Payload { msg: secret, aad })
        .map_err(|_| VaultV3Error::Crypto)?;

    if encrypted.len() != SLOT_CIPHERTEXT_LEN {
        return Err(VaultV3Error::Crypto);
    }

    let mut slot = Vec::with_capacity(SLOT_LEN);
    slot.extend_from_slice(&salt);
    slot.extend_from_slice(&nonce);
    slot.extend_from_slice(&encrypted);

    Ok(slot)
}

fn derive_wrapping_key(pin: &str, salt: &[u8]) -> Result<Zeroizing<[u8; KEY_LEN]>, VaultV3Error> {
    if salt.len() != SALT_LEN {
        return Err(VaultV3Error::InvalidEnvelope);
    }

    let params = Params::new(
        ARGON_MEMORY_KIB,
        ARGON_ITERATIONS,
        ARGON_LANES,
        Some(KEY_LEN),
    )
    .map_err(|_| VaultV3Error::KeyDerivation)?;

    let argon = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);
    let mut key = Zeroizing::new([0u8; KEY_LEN]);

    argon
        .hash_password_into(pin.as_bytes(), salt, &mut *key)
        .map_err(|_| VaultV3Error::KeyDerivation)?;

    Ok(key)
}

fn cipher_for(key: &[u8; KEY_LEN]) -> Result<ChaCha20Poly1305, VaultV3Error> {
    ChaCha20Poly1305::new_from_slice(key).map_err(|_| VaultV3Error::InvalidKeyMaterial)
}

/// Entsperrmaterial bleibt vollständig innerhalb des Rust-Crates.
pub(crate) struct VaultV3SessionMaterial {
    pub(crate) dek: Zeroizing<[u8; KEY_LEN]>,
    pub(crate) payload: Zeroizing<Vec<u8>>,
    pub(crate) vault_id: [u8; VAULT_ID_LEN],
}

pub(crate) enum VaultV3SessionUnlock {
    Real(VaultV3SessionMaterial),
    DecoyTriggered,
}

/// Interne Entsperrung für die spätere Rust-Session-Registry.
pub(crate) fn unlock_v3_material(
    blob: &[u8],
    pin: &str,
) -> Result<VaultV3SessionUnlock, VaultV3Error> {
    if pin.is_empty()
        || blob.len() < HEADER_LEN + TAG_LEN
        || blob.len() > HEADER_LEN + MAX_VAULT_PAYLOAD_BYTES + TAG_LEN
        || !blob.starts_with(MAGIC)
    {
        return Err(VaultV3Error::InvalidEnvelope);
    }

    let vault_id_start = 8;
    let vault_id_end = vault_id_start + VAULT_ID_LEN;
    let vault_id_slice = &blob[vault_id_start..vault_id_end];

    let mut vault_id = [0u8; VAULT_ID_LEN];
    vault_id.copy_from_slice(vault_id_slice);

    let real_start = vault_id_end;
    let decoy_start = real_start + SLOT_LEN;
    let payload_nonce_start = decoy_start + SLOT_LEN;

    let real_aad = bound_aad(REAL_SLOT_AAD, vault_id_slice);
    let decoy_aad = bound_aad(DECOY_SLOT_AAD, vault_id_slice);
    let data_aad = bound_aad(DATA_AAD, vault_id_slice);

    let payload_nonce = &blob[payload_nonce_start..payload_nonce_start + NONCE_LEN];
    let encrypted_payload = &blob[HEADER_LEN..];

    if encrypted_payload.len() < TAG_LEN {
        return Err(VaultV3Error::InvalidEnvelope);
    }

    if let Some(dek) = try_open_slot(pin, &blob[real_start..real_start + SLOT_LEN], &real_aad)? {
        let cipher = cipher_for(&dek)?;
        let plaintext = cipher
            .decrypt(
                Nonce::from_slice(payload_nonce),
                Payload {
                    msg: encrypted_payload,
                    aad: &data_aad,
                },
            )
            .map_err(|_| VaultV3Error::Crypto)?;

        return Ok(VaultV3SessionUnlock::Real(VaultV3SessionMaterial {
            dek,
            payload: Zeroizing::new(plaintext),
            vault_id,
        }));
    }

    if try_open_slot(pin, &blob[decoy_start..decoy_start + SLOT_LEN], &decoy_aad)?.is_some() {
        return Ok(VaultV3SessionUnlock::DecoyTriggered);
    }

    Err(VaultV3Error::InvalidPin)
}

/// Öffentliche Blob-API: gibt weiterhin ausschließlich Nutzdaten zurück.
pub fn unlock_v3_blob(blob: &[u8], pin: &str) -> Result<VaultV3Unlock, VaultV3Error> {
    match unlock_v3_material(blob, pin)? {
        VaultV3SessionUnlock::Real(material) => Ok(VaultV3Unlock::Real(material.payload)),
        VaultV3SessionUnlock::DecoyTriggered => Ok(VaultV3Unlock::DecoyTriggered),
    }
}

fn try_open_slot(
    pin: &str,
    slot: &[u8],
    aad: &[u8],
) -> Result<Option<Zeroizing<[u8; KEY_LEN]>>, VaultV3Error> {
    if slot.len() != SLOT_LEN {
        return Err(VaultV3Error::InvalidEnvelope);
    }

    let salt = &slot[..SALT_LEN];
    let nonce = &slot[SALT_LEN..SALT_LEN + NONCE_LEN];
    let encrypted = &slot[SALT_LEN + NONCE_LEN..];

    let wrapping_key = derive_wrapping_key(pin, salt)?;
    let cipher = cipher_for(&wrapping_key)?;

    let plaintext = match cipher.decrypt(
        Nonce::from_slice(nonce),
        Payload {
            msg: encrypted,
            aad,
        },
    ) {
        Ok(value) => Zeroizing::new(value),
        Err(_) => return Ok(None),
    };

    if plaintext.len() != KEY_LEN {
        return Ok(None);
    }

    let mut secret = Zeroizing::new([0u8; KEY_LEN]);
    secret.copy_from_slice(&plaintext);

    Ok(Some(secret))
}

/// Leitet getrennte Schlüsselbereiche für Kontakte und Gruppen ab.
/// Der DEK wird nicht verändert oder zurückgegeben.
pub fn derive_v3_subkey(
    dek: &[u8; KEY_LEN],
    domain: &str,
) -> Result<Zeroizing<[u8; KEY_LEN]>, VaultV3Error> {
    let info = match domain {
        "contacts" => b"shadowspeak-v3/contacts".as_slice(),
        "groups" => b"shadowspeak-v3/groups".as_slice(),
        _ => return Err(VaultV3Error::InvalidKeyMaterial),
    };

    let hkdf = Hkdf::<Sha3_256>::new(Some(b"shadowspeak-v3-key-schedule"), dek);

    let mut output = Zeroizing::new([0u8; KEY_LEN]);
    hkdf.expand(info, &mut *output)
        .map_err(|_| VaultV3Error::KeyDerivation)?;

    Ok(output)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn real_pin_unlocks_payload() {
        let blob = build_v3_blob("real-1234", "decoy-9876", b"secret data").unwrap();

        match unlock_v3_blob(&blob, "real-1234").unwrap() {
            VaultV3Unlock::Real(data) => assert_eq!(&data[..], b"secret data"),
            VaultV3Unlock::DecoyTriggered => panic!("real PIN triggered decoy"),
        }
    }

    #[test]
    fn decoy_pin_never_returns_real_payload() {
        let blob = build_v3_blob("real-1234", "decoy-9876", b"secret data").unwrap();

        assert!(matches!(
            unlock_v3_blob(&blob, "decoy-9876").unwrap(),
            VaultV3Unlock::DecoyTriggered
        ));
    }

    #[test]
    fn wrong_pin_is_rejected() {
        let blob = build_v3_blob("real-1234", "decoy-9876", b"secret data").unwrap();

        assert!(matches!(
            unlock_v3_blob(&blob, "wrong-pin"),
            Err(VaultV3Error::InvalidPin)
        ));
    }

    #[test]
    fn tampered_payload_is_rejected() {
        let mut blob = build_v3_blob("real-1234", "decoy-9876", b"secret data").unwrap();

        let last = blob.len() - 1;
        blob[last] ^= 0x80;

        assert!(matches!(
            unlock_v3_blob(&blob, "real-1234"),
            Err(VaultV3Error::Crypto)
        ));
    }

    #[test]
    fn damaged_real_slot_does_not_trigger_decoy_for_real_pin() {
        let mut blob = build_v3_blob("real-1234", "decoy-9876", b"secret data").unwrap();
        let offset = 8 + VAULT_ID_LEN + SALT_LEN + NONCE_LEN;
        blob[offset] ^= 1;

        assert!(matches!(
            unlock_v3_blob(&blob, "real-1234"),
            Err(VaultV3Error::InvalidPin)
        ));
        assert!(matches!(
            unlock_v3_blob(&blob, "decoy-9876").unwrap(),
            VaultV3Unlock::DecoyTriggered
        ));
    }

    #[test]
    fn real_and_decoy_slots_contain_independent_secrets() {
        let blob = build_v3_blob("real-1234", "decoy-9876", b"secret data").unwrap();
        let vault_id = &blob[8..8 + VAULT_ID_LEN];
        let real_start = 8 + VAULT_ID_LEN;
        let decoy_start = real_start + SLOT_LEN;
        let real_aad = bound_aad(REAL_SLOT_AAD, vault_id);
        let decoy_aad = bound_aad(DECOY_SLOT_AAD, vault_id);

        let real = try_open_slot(
            "real-1234",
            &blob[real_start..real_start + SLOT_LEN],
            &real_aad,
        )
        .unwrap()
        .unwrap();

        let decoy = try_open_slot(
            "decoy-9876",
            &blob[decoy_start..decoy_start + SLOT_LEN],
            &decoy_aad,
        )
        .unwrap()
        .unwrap();

        assert_ne!(&real[..], &decoy[..]);
    }

    #[test]
    fn components_from_another_vault_cannot_be_transplanted() {
        let mut first = build_v3_blob("real-1234", "decoy-9876", b"first").unwrap();
        let second = build_v3_blob("real-1234", "decoy-9876", b"second").unwrap();
        let start = 8 + VAULT_ID_LEN;
        let end = start + SLOT_LEN;

        first[start..end].copy_from_slice(&second[start..end]);
        assert!(matches!(
            unlock_v3_blob(&first, "real-1234"),
            Err(VaultV3Error::InvalidPin)
        ));

        let mut first = build_v3_blob("real-1234", "decoy-9876", b"first!").unwrap();
        let second = build_v3_blob("real-1234", "decoy-9876", b"second").unwrap();
        let nonce_start = HEADER_LEN - NONCE_LEN;
        first[nonce_start..].copy_from_slice(&second[nonce_start..]);

        assert!(matches!(
            unlock_v3_blob(&first, "real-1234"),
            Err(VaultV3Error::Crypto)
        ));
    }

    #[test]
    fn contacts_and_groups_keys_are_domain_separated() {
        let dek = [42u8; KEY_LEN];

        let contacts = derive_v3_subkey(&dek, "contacts").unwrap();
        let groups = derive_v3_subkey(&dek, "groups").unwrap();
        let contacts_again = derive_v3_subkey(&dek, "contacts").unwrap();

        assert_eq!(*contacts, *contacts_again);
        assert_ne!(*contacts, *groups);
    }

    #[test]
    fn unsupported_key_domain_is_rejected() {
        let dek = [42u8; KEY_LEN];

        assert!(matches!(
            derive_v3_subkey(&dek, "identity"),
            Err(VaultV3Error::InvalidKeyMaterial)
        ));
    }

    #[test]
    fn duplicate_pins_are_rejected() {
        assert!(matches!(
            build_v3_blob("same-pin", "same-pin", b"data"),
            Err(VaultV3Error::InvalidPin)
        ));
    }

    #[test]
    fn invalid_magic_is_rejected() {
        let mut blob = build_v3_blob("real-1234", "decoy-9876", b"secret data").unwrap();
        blob[0] ^= 1;

        assert!(matches!(
            unlock_v3_blob(&blob, "real-1234"),
            Err(VaultV3Error::InvalidEnvelope)
        ));
    }
}
