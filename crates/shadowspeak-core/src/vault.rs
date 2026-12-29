use argon2::{
    password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString},
    Argon2,
};
use hkdf::Hkdf;
use rand_core::{OsRng, RngCore};
use sha3::Sha3_256;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use thiserror::Error;
use zeroize::Zeroizing;
#[cfg(test)]
use zeroize::{Zeroize, ZeroizeOnDrop};

use crate::crypto::{decrypt_aead, encrypt_aead, SessionKey};

const V2_MAGIC: &[u8; 8] = b"SHDWV002";
const V2_SALT_LEN: usize = 16;
const V2_SLOT_PLAIN_LEN: usize = 33;
const V2_SLOT_WIRE_LEN: usize = 12 + V2_SLOT_PLAIN_LEN + 16;
const V2_SLOT_LEN: usize = V2_SALT_LEN + V2_SLOT_WIRE_LEN;
const V2_HEADER_LEN: usize = 8 + 2 * V2_SLOT_LEN;
const V2_SLOT_AAD: &[u8] = b"shadowspeak-v2-pin-slot";
const V2_DATA_AAD: &[u8] = b"shadowspeak-v2-data";

#[derive(Debug, Error)]
pub enum VaultError {
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("password hash error")]
    HashError,
    #[error("crypto error")]
    CryptoError,
    #[error("invalid pin or configuration")]
    InvalidPin,
    #[error("vault already initialized")]
    AlreadyInitialized,
    #[error("version not higher")]
    VersionNotHigher,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VaultStatus {
    None,
    Legacy,
    V2,
    Corrupt,
}

#[derive(Debug)]
pub enum UnlockOutcome {
    UnlockedReal(Zeroizing<Vec<u8>>),
    DecoyTriggered,
}

#[cfg(test)]
#[derive(Zeroize, ZeroizeOnDrop)]
struct VaultSecrets {
    real_pin_hash: String,
    fake_pin_hash: String,
    master_key: [u8; 32],
}

struct LegacyMetadata {
    real_hash: Zeroizing<String>,
    fake_hash: Zeroizing<String>,
    wrapped_master_key: Zeroizing<Vec<u8>>,
}

pub struct SecureVault {
    vault_file: PathBuf,
    meta_file: PathBuf,
    v2_file: PathBuf,
}

impl SecureVault {
    pub fn new(base_dir: &Path) -> Self {
        Self {
            vault_file: base_dir.join("shadow_vault.bin"),
            meta_file: base_dir.join("shadow_auth.meta"),
            v2_file: base_dir.join("shadow_vault.v2"),
        }
    }

    pub fn status(&self) -> VaultStatus {
        let v2_exists = self.v2_file.exists();
        let legacy_meta_exists = self.meta_file.exists();
        let legacy_vault_exists = self.vault_file.exists();

        // Gleichzeitige V2- und Legacy-Dateien sind ein mehrdeutiger Zustand.
        // Niemals automatisch eines der Formate bevorzugen.
        if v2_exists && (legacy_meta_exists || legacy_vault_exists) {
            return VaultStatus::Corrupt;
        }

        if v2_exists {
            return match fs::read(&self.v2_file) {
                Ok(bytes) if bytes.starts_with(V2_MAGIC) => VaultStatus::V2,
                _ => VaultStatus::Corrupt,
            };
        }

        if legacy_meta_exists && legacy_vault_exists {
            return VaultStatus::Legacy;
        }

        if legacy_meta_exists || legacy_vault_exists {
            return VaultStatus::Corrupt;
        }

        VaultStatus::None
    }

    pub fn exists(&self) -> bool {
        matches!(self.status(), VaultStatus::Legacy | VaultStatus::V2)
    }

    pub fn init(
        &self,
        real_pin: &str,
        fake_pin: &str,
        initial_payload: &[u8],
    ) -> Result<(), VaultError> {
        validate_pins(real_pin, fake_pin)?;

        if self.status() != VaultStatus::None {
            return Err(VaultError::AlreadyInitialized);
        }

        if let Some(parent) = self.v2_file.parent() {
            fs::create_dir_all(parent)?;
        }

        let blob = build_v2_blob(real_pin, fake_pin, initial_payload)?;
        write_all_and_sync(&self.v2_file, &blob)?;
        Ok(())
    }

    pub fn unlock(&self, pin_attempt: &str) -> Result<UnlockOutcome, VaultError> {
        match self.status() {
            VaultStatus::V2 => {
                let blob = Zeroizing::new(fs::read(&self.v2_file)?);
                match unlock_v2_blob(&blob, pin_attempt)? {
                    UnlockOutcome::DecoyTriggered => Ok(UnlockOutcome::DecoyTriggered),
                    real => Ok(real),
                }
            }
            VaultStatus::Legacy => self.unlock_legacy(pin_attempt),
            _ => Err(VaultError::InvalidPin),
        }
    }

    fn unlock_legacy(&self, pin_attempt: &str) -> Result<UnlockOutcome, VaultError> {
        let metadata = self.read_legacy_metadata()?;

        if verify_pin(pin_attempt, &metadata.fake_hash) {
            return Ok(UnlockOutcome::DecoyTriggered);
        }

        if !verify_pin(pin_attempt, &metadata.real_hash) {
            return Err(VaultError::InvalidPin);
        }

        let master_key = unwrap_legacy_master(
            pin_attempt,
            &metadata.real_hash,
            &metadata.wrapped_master_key,
        )?;

        let encrypted_data = Zeroizing::new(fs::read(&self.vault_file)?);
        let payload = decrypt_aead(&master_key, b"vault-data", &encrypted_data)
            .map_err(|_| VaultError::CryptoError)?;

        Ok(UnlockOutcome::UnlockedReal(Zeroizing::new(payload)))
    }

    pub fn migrate_legacy(&self, real_pin: &str, fake_pin: &str) -> Result<(), VaultError> {
        validate_pins(real_pin, fake_pin)?;

        if self.status() != VaultStatus::Legacy {
            return Err(VaultError::InvalidPin);
        }

        let metadata = self.read_legacy_metadata()?;

        if !verify_pin(real_pin, &metadata.real_hash) || !verify_pin(fake_pin, &metadata.fake_hash)
        {
            return Err(VaultError::InvalidPin);
        }

        let master_key =
            unwrap_legacy_master(real_pin, &metadata.real_hash, &metadata.wrapped_master_key)?;

        let encrypted_data = Zeroizing::new(fs::read(&self.vault_file)?);
        let payload = Zeroizing::new(
            decrypt_aead(&master_key, b"vault-data", &encrypted_data)
                .map_err(|_| VaultError::CryptoError)?,
        );

        let new_blob = build_v2_blob(real_pin, fake_pin, &payload)?;

        if self.v2_file.exists() {
            return Err(VaultError::InvalidPin);
        }

        write_all_and_sync(&self.v2_file, &new_blob)?;

        let verification_result = (|| -> Result<(), VaultError> {
            let verification_blob = Zeroizing::new(fs::read(&self.v2_file)?);

            match unlock_v2_blob(&verification_blob, real_pin)? {
                UnlockOutcome::UnlockedReal(check_payload)
                    if check_payload.as_slice() == payload.as_slice() => {}
                _ => return Err(VaultError::CryptoError),
            }

            match unlock_v2_blob(&verification_blob, fake_pin)? {
                UnlockOutcome::DecoyTriggered => {}
                _ => return Err(VaultError::CryptoError),
            }

            Ok(())
        })();

        if let Err(error) = verification_result {
            // Die Legacy-Dateien bleiben erhalten. Nur die in diesem
            // Migrationsversuch neu angelegte V2-Datei wird entfernt.
            shred_file(&self.v2_file)?;
            return Err(error);
        }

        // Erst nach erfolgreicher Prüfung beider PIN-Slots Legacy entfernen.
        shred_file(&self.meta_file)?;
        shred_file(&self.vault_file)?;

        Ok(())
    }

    fn read_legacy_metadata(&self) -> Result<LegacyMetadata, VaultError> {
        let meta_blob = Zeroizing::new(fs::read(&self.meta_file)?);

        if meta_blob.len() < 34 {
            return Err(VaultError::CryptoError);
        }

        let mut meta_key_bytes = Zeroizing::new([0u8; 32]);
        meta_key_bytes.copy_from_slice(&meta_blob[..32]);
        let meta_key = SessionKey(*meta_key_bytes);

        let wrap_len = u16::from_be_bytes([meta_blob[32], meta_blob[33]]) as usize;
        let wrap_end = 34usize
            .checked_add(wrap_len)
            .ok_or(VaultError::CryptoError)?;

        if meta_blob.len() <= wrap_end {
            return Err(VaultError::CryptoError);
        }

        let wrapped_master_key = Zeroizing::new(meta_blob[34..wrap_end].to_vec());
        let encrypted_meta = Zeroizing::new(meta_blob[wrap_end..].to_vec());

        let plain_hashes = Zeroizing::new(
            decrypt_aead(&meta_key, b"vault-meta", &encrypted_meta)
                .map_err(|_| VaultError::CryptoError)?,
        );

        let hashes_text = Zeroizing::new(
            String::from_utf8(plain_hashes.to_vec()).map_err(|_| VaultError::CryptoError)?,
        );

        let mut lines = hashes_text.lines();
        let real_hash = Zeroizing::new(lines.next().ok_or(VaultError::CryptoError)?.to_owned());
        let fake_hash = Zeroizing::new(lines.next().ok_or(VaultError::CryptoError)?.to_owned());

        if real_hash.is_empty() || fake_hash.is_empty() || lines.next().is_some() {
            return Err(VaultError::CryptoError);
        }

        Ok(LegacyMetadata {
            real_hash,
            fake_hash,
            wrapped_master_key,
        })
    }

    pub fn rekey_real_pin(
        &self,
        current_pin: &str,
        new_pin: &str,
        fake_pin: &str,
    ) -> Result<(), VaultError> {
        if self.status() != VaultStatus::V2 {
            return Err(VaultError::InvalidPin);
        }
        validate_pins(new_pin, fake_pin)?;
        if current_pin == new_pin {
            return Err(VaultError::InvalidPin);
        }

        let payload = match self.unlock(current_pin)? {
            UnlockOutcome::UnlockedReal(payload) => payload,
            UnlockOutcome::DecoyTriggered => return Err(VaultError::InvalidPin),
        };

        let blob = Zeroizing::new(build_v2_blob(new_pin, fake_pin, payload.as_slice())?);
        write_all_and_sync(&self.v2_file, blob.as_slice())?;
        Ok(())
    }

    pub fn crypto_shred(&self) -> Result<(), VaultError> {
        let mut first_error: Option<VaultError> = None;

        // Jede bekannte Vault-Datei unabhängig bearbeiten.
        for path in [&self.v2_file, &self.vault_file, &self.meta_file] {
            if let Err(error) = shred_file(path) {
                if first_error.is_none() {
                    first_error = Some(error);
                }
            }
        }

        // ContactStore und GroupStore speichern Real-Mode-Daten unterhalb des Vault-Verzeichnisses.
        if let Some(vault_dir) = self.vault_file.parent() {
            let contacts_dir = vault_dir.join("real_mode");

            for path in [
                contacts_dir.join("contacts.json"),
                contacts_dir.join("contacts.enc"),
                contacts_dir.join("contacts.json.tmp"),
                contacts_dir.join("contacts.enc.tmp"),
                contacts_dir.join("groups.enc"),
                contacts_dir.join("groups.enc.tmp"),
            ] {
                if let Err(error) = shred_file(&path) {
                    if first_error.is_none() {
                        first_error = Some(error);
                    }
                }
            }

            // Auch bei einem Fehler weitere bekannte Temp-Dateien bearbeiten.
            if let Err(error) = shred_vault_temp_files(vault_dir) {
                if first_error.is_none() {
                    first_error = Some(error);
                }
            }
        }

        match first_error {
            Some(error) => Err(error),
            None => Ok(()),
        }
    }

    /// Prüft ausschließlich, ob das Inaktivitätslimit erreicht wurde.
    ///
    /// Diese Prüfung verändert oder löscht niemals Vault-Daten.
    pub fn inactivity_limit_reached(elapsed_secs: u64, max_inactive_secs: u64) -> bool {
        elapsed_secs >= max_inactive_secs
    }

    #[cfg(test)]
    pub(crate) fn init_legacy_for_test(
        &self,
        real_pin: &str,
        fake_pin: &str,
        initial_payload: &[u8],
    ) -> Result<(), VaultError> {
        validate_pins(real_pin, fake_pin)?;

        let real_hash = hash_pin(real_pin)?;
        let fake_hash = hash_pin(fake_pin)?;

        let mut master_key = Zeroizing::new([0u8; 32]);
        OsRng.fill_bytes(&mut *master_key);

        let secrets = VaultSecrets {
            real_pin_hash: real_hash,
            fake_pin_hash: fake_hash,
            master_key: *master_key,
        };

        let mut meta_key_bytes = Zeroizing::new([0u8; 32]);
        OsRng.fill_bytes(&mut *meta_key_bytes);
        let meta_key = SessionKey(*meta_key_bytes);

        let serialized_hashes = format!("{}\n{}", secrets.real_pin_hash, secrets.fake_pin_hash);

        let encrypted_meta = encrypt_aead(&meta_key, b"vault-meta", serialized_hashes.as_bytes())
            .map_err(|_| VaultError::CryptoError)?;

        let wrap_key = derive_pin_wrapping_key(real_pin, &secrets.real_pin_hash)?;

        let wrapped_master_key =
            encrypt_aead(&wrap_key, b"wrapped-master-key", &secrets.master_key)
                .map_err(|_| VaultError::CryptoError)?;

        let wrap_len = u16::try_from(wrapped_master_key.len())
            .map_err(|_| VaultError::CryptoError)?
            .to_be_bytes();

        let mut meta_blob = Vec::new();
        meta_blob.extend_from_slice(&meta_key.0);
        meta_blob.extend_from_slice(&wrap_len);
        meta_blob.extend_from_slice(&wrapped_master_key);
        meta_blob.extend_from_slice(&encrypted_meta);

        let vault_key = SessionKey(secrets.master_key);
        let encrypted_data = encrypt_aead(&vault_key, b"vault-data", initial_payload)
            .map_err(|_| VaultError::CryptoError)?;

        write_all_and_sync(&self.meta_file, &meta_blob)?;
        write_all_and_sync(&self.vault_file, &encrypted_data)?;

        meta_blob.zeroize();
        Ok(())
    }
}

fn validate_pins(real_pin: &str, fake_pin: &str) -> Result<(), VaultError> {
    if real_pin.is_empty() || fake_pin.is_empty() || real_pin == fake_pin {
        return Err(VaultError::InvalidPin);
    }

    Ok(())
}

fn build_v2_blob(real_pin: &str, fake_pin: &str, payload: &[u8]) -> Result<Vec<u8>, VaultError> {
    validate_pins(real_pin, fake_pin)?;

    let mut master_key = Zeroizing::new([0u8; 32]);
    OsRng.fill_bytes(&mut *master_key);

    let real_slot = build_v2_slot(real_pin, 1, &master_key)?;
    let fake_slot = build_v2_slot(fake_pin, 2, &master_key)?;

    let vault_key = SessionKey(*master_key);
    let encrypted_payload =
        encrypt_aead(&vault_key, V2_DATA_AAD, payload).map_err(|_| VaultError::CryptoError)?;

    let mut blob = Vec::with_capacity(V2_HEADER_LEN + encrypted_payload.len());

    blob.extend_from_slice(V2_MAGIC);
    blob.extend_from_slice(&real_slot);
    blob.extend_from_slice(&fake_slot);
    blob.extend_from_slice(&encrypted_payload);

    Ok(blob)
}

fn build_v2_slot(pin: &str, role: u8, master_key: &[u8; 32]) -> Result<Vec<u8>, VaultError> {
    let mut salt = Zeroizing::new([0u8; V2_SALT_LEN]);
    OsRng.fill_bytes(&mut *salt);

    let wrapping_key = derive_v2_wrapping_key(pin, &salt[..])?;

    let mut plaintext = Zeroizing::new(Vec::with_capacity(V2_SLOT_PLAIN_LEN));
    plaintext.push(role);
    plaintext.extend_from_slice(master_key);

    let wrapped = encrypt_aead(&wrapping_key, V2_SLOT_AAD, &plaintext)
        .map_err(|_| VaultError::CryptoError)?;

    if wrapped.len() != V2_SLOT_WIRE_LEN {
        return Err(VaultError::CryptoError);
    }

    let mut slot = Vec::with_capacity(V2_SLOT_LEN);
    slot.extend_from_slice(&salt[..]);
    slot.extend_from_slice(&wrapped);

    Ok(slot)
}

fn derive_v2_wrapping_key(pin: &str, salt: &[u8]) -> Result<SessionKey, VaultError> {
    // Argon2id mit projektweit gepinnten Parametern (kdf.rs).
    // ACHTUNG: Bestehende v2-Vaults, die mit Argon2::default() erzeugt wurden,
    // sind nach dieser Änderung nicht mehr lesbar. Für den Prototyp ist das
    // akzeptabel; eine Migrationslogik ist nicht implementiert.
    let mut key = Zeroizing::new([0u8; 32]);
    let params = crate::kdf::kdf_params();

    Argon2::new(argon2::Algorithm::Argon2id, argon2::Version::V0x13, params)
        .hash_password_into(pin.as_bytes(), salt, &mut *key)
        .map_err(|_| VaultError::HashError)?;

    Ok(SessionKey(*key))
}

fn unlock_v2_blob(blob: &[u8], pin: &str) -> Result<UnlockOutcome, VaultError> {
    if blob.len() < V2_HEADER_LEN + 12 + 16 || !blob.starts_with(V2_MAGIC) {
        return Err(VaultError::CryptoError);
    }

    let payload_wire = &blob[V2_HEADER_LEN..];

    for slot_index in 0..2 {
        let slot_start = 8 + slot_index * V2_SLOT_LEN;
        let salt_end = slot_start + V2_SALT_LEN;
        let slot_end = salt_end + V2_SLOT_WIRE_LEN;

        let salt = &blob[slot_start..salt_end];
        let wrapped = &blob[salt_end..slot_end];

        let wrapping_key = derive_v2_wrapping_key(pin, salt)?;

        let Ok(plain_slot) = decrypt_aead(&wrapping_key, V2_SLOT_AAD, wrapped) else {
            continue;
        };

        let plain_slot = Zeroizing::new(plain_slot);

        if plain_slot.len() != V2_SLOT_PLAIN_LEN {
            continue;
        }

        let role = plain_slot[0];

        let mut master_key_bytes = Zeroizing::new([0u8; 32]);
        master_key_bytes.copy_from_slice(&plain_slot[1..]);

        let vault_key = SessionKey(*master_key_bytes);

        match role {
            1 => {
                let payload = decrypt_aead(&vault_key, V2_DATA_AAD, payload_wire)
                    .map_err(|_| VaultError::CryptoError)?;

                return Ok(UnlockOutcome::UnlockedReal(Zeroizing::new(payload)));
            }
            2 => return Ok(UnlockOutcome::DecoyTriggered),
            _ => continue,
        }
    }

    Err(VaultError::InvalidPin)
}

fn unwrap_legacy_master(
    pin: &str,
    real_hash: &str,
    wrapped_master_key: &[u8],
) -> Result<SessionKey, VaultError> {
    let wrap_key = derive_pin_wrapping_key(pin, real_hash)?;

    let raw_master = Zeroizing::new(
        decrypt_aead(&wrap_key, b"wrapped-master-key", wrapped_master_key)
            .map_err(|_| VaultError::CryptoError)?,
    );

    if raw_master.len() != 32 {
        return Err(VaultError::CryptoError);
    }

    let mut master_key = Zeroizing::new([0u8; 32]);
    master_key.copy_from_slice(&raw_master);

    Ok(SessionKey(*master_key))
}

fn derive_pin_wrapping_key(pin: &str, pin_hash_context: &str) -> Result<SessionKey, VaultError> {
    // Legacy-Vault (shadow_auth.meta): HKDF direkt auf PIN.
    // Dieser Pfad wird nur noch für die Migration alter Vaults gelesen.
    // Neue Vaults verwenden das v2-Format mit Argon2id + Salt.
    // Eine Umstellung auf Argon2id würde bestehende Legacy-Vaults unlesbar
    // machen, ohne dass eine Migrationslogik existiert.
    let hk = Hkdf::<Sha3_256>::new(Some(pin_hash_context.as_bytes()), pin.as_bytes());

    let mut okm = Zeroizing::new([0u8; 32]);

    hk.expand(b"shadowspeak-v0.1-vault-wrap", &mut *okm)
        .map_err(|_| VaultError::CryptoError)?;

    Ok(SessionKey(*okm))
}

fn shred_vault_temp_files(base_dir: &Path) -> Result<(), VaultError> {
    const PREFIXES: [&str; 3] = [
        ".shadow_vault.bin.",
        ".shadow_auth.meta.",
        ".shadow_vault.v2.",
    ];

    let entries = match fs::read_dir(base_dir) {
        Ok(entries) => entries,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(()),
        Err(error) => return Err(error.into()),
    };

    let mut candidates = Vec::new();
    let mut first_error: Option<VaultError> = None;

    for entry in entries {
        let entry = match entry {
            Ok(entry) => entry,
            Err(error) => {
                if first_error.is_none() {
                    first_error = Some(error.into());
                }
                continue;
            }
        };

        match entry.file_type() {
            Ok(file_type) if file_type.is_file() => {}
            Ok(_) => continue,
            Err(error) => {
                if first_error.is_none() {
                    first_error = Some(error.into());
                }
                continue;
            }
        }

        let name = entry.file_name();
        let Some(name) = name.to_str() else {
            continue;
        };

        let matches_pattern = PREFIXES.iter().any(|prefix| {
            name.strip_prefix(prefix)
                .and_then(|suffix| suffix.strip_suffix(".tmp"))
                .is_some_and(|suffix| {
                    suffix.len() == 32 && suffix.bytes().all(|byte| byte.is_ascii_hexdigit())
                })
        });

        if matches_pattern {
            candidates.push(entry.path());
        }
    }

    for path in candidates {
        if let Err(error) = shred_file(&path) {
            if first_error.is_none() {
                first_error = Some(error);
            }
        }
    }

    match first_error {
        Some(error) => Err(error),
        None => Ok(()),
    }
}

fn shred_file(path: &Path) -> Result<(), VaultError> {
    if !path.exists() {
        return Ok(());
    }

    let len = fs::metadata(path)?.len() as usize;
    let mut random_bytes = Zeroizing::new(vec![0u8; len.max(64)]);
    OsRng.fill_bytes(&mut random_bytes);

    write_all_and_sync(path, &random_bytes)?;
    fs::remove_file(path)?;

    if let Some(parent) = path.parent() {
        if let Ok(dir) = fs::File::open(parent) {
            let _ = dir.sync_all();
        }
    }

    Ok(())
}

fn write_all_and_sync(path: &Path, data: &[u8]) -> Result<(), VaultError> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }

    let mut random_suffix = Zeroizing::new([0u8; 16]);
    OsRng.fill_bytes(&mut *random_suffix);

    let suffix = random_suffix
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect::<String>();

    let file_name = path
        .file_name()
        .and_then(|value| value.to_str())
        .unwrap_or("vault");

    let temp_path = path.with_file_name(format!(".{file_name}.{suffix}.tmp"));

    let result = (|| -> Result<(), VaultError> {
        let mut file = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&temp_path)?;

        file.write_all(data)?;
        file.sync_all()?;
        drop(file);

        fs::rename(&temp_path, path)?;

        if let Some(parent) = path.parent() {
            if let Ok(dir) = fs::File::open(parent) {
                let _ = dir.sync_all();
            }
        }

        Ok(())
    })();

    if result.is_err() {
        let _ = fs::remove_file(&temp_path);
    }

    result
}

fn hash_pin(pin: &str) -> Result<String, VaultError> {
    let salt = SaltString::generate(&mut OsRng);

    let hash = Argon2::default()
        .hash_password(pin.as_bytes(), &salt)
        .map_err(|_| VaultError::HashError)?;

    Ok(hash.to_string())
}

fn verify_pin(pin: &str, encoded_hash: &str) -> bool {
    let Ok(parsed) = PasswordHash::new(encoded_hash) else {
        return false;
    };

    Argon2::default()
        .verify_password(pin.as_bytes(), &parsed)
        .is_ok()
}

pub fn hash_screensaver_password(password: &str) -> Result<String, VaultError> {
    if !is_valid_screensaver_password(password) {
        return Err(VaultError::InvalidPin);
    }

    hash_pin(password)
}

pub fn verify_screensaver_password(password: &str, encoded_hash: &str) -> bool {
    (is_valid_screensaver_password(password) || is_valid_legacy_screensaver_password(password))
        && verify_pin(password, encoded_hash)
}

fn is_valid_screensaver_password(password: &str) -> bool {
    let bytes = password.as_bytes();
    (6..=12).contains(&bytes.len()) && bytes.iter().all(u8::is_ascii_digit)
}

fn is_valid_legacy_screensaver_password(password: &str) -> bool {
    let bytes = password.as_bytes();

    bytes.len() >= 12
        && bytes.len() <= 256
        && bytes.iter().all(u8::is_ascii_alphanumeric)
        && bytes.iter().any(u8::is_ascii_alphabetic)
        && bytes.iter().any(u8::is_ascii_digit)
}

#[cfg(test)]
mod vault_tests {
    use super::*;

    #[test]
    fn crypto_shred_removes_vault_and_real_mode_contacts() {
        let dir = std::env::temp_dir().join(format!(
            "shadowspeak_crypto_shred_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));

        let vault = SecureVault::new(&dir);
        vault.init("1234", "999999", b"geheimer-payload").unwrap();

        let contacts_dir = dir.join("real_mode");
        fs::create_dir_all(&contacts_dir).unwrap();

        let contact_files = [
            contacts_dir.join("contacts.json"),
            contacts_dir.join("contacts.enc"),
            contacts_dir.join("contacts.json.tmp"),
            contacts_dir.join("contacts.enc.tmp"),
        ];

        for file in &contact_files {
            fs::write(file, b"sensitive-contact-data").unwrap();
        }

        let suffix = "0123456789abcdef0123456789abcdef";
        let temp_files = [
            dir.join(format!(".shadow_vault.bin.{suffix}.tmp")),
            dir.join(format!(".shadow_auth.meta.{suffix}.tmp")),
            dir.join(format!(".shadow_vault.v2.{suffix}.tmp")),
        ];

        for file in &temp_files {
            fs::write(file, b"sensitive-temporary-vault-data").unwrap();
        }

        // Ähnlich aussehende, aber ungültige oder fremde Dateien bleiben erhalten.
        let unrelated_file = dir.join(".shadow_vault.bin.not-a-valid-suffix.tmp");
        let unrelated_other_file = dir.join("unrelated.data");
        fs::write(&unrelated_file, b"keep").unwrap();
        fs::write(&unrelated_other_file, b"keep").unwrap();

        vault
            .crypto_shred()
            .expect("Panic-Wipe muss erfolgreich sein");

        assert!(!vault.exists(), "Vault-Dateien müssen gelöscht sein");

        for file in &contact_files {
            assert!(
                !file.exists(),
                "Datei wurde nicht gelöscht: {}",
                file.display()
            );
        }

        for file in &temp_files {
            assert!(
                !file.exists(),
                "Temporäre Vault-Datei wurde nicht gelöscht: {}",
                file.display()
            );
        }

        assert!(
            unrelated_file.exists(),
            "Ungültige Dateinamen dürfen nicht gelöscht werden"
        );
        assert!(
            unrelated_other_file.exists(),
            "Fremde Dateien dürfen nicht gelöscht werden"
        );

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn crypto_shred_continues_after_contact_deletion_failure() {
        let dir = std::env::temp_dir().join(format!(
            "shadowspeak_crypto_shred_continue_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));

        let vault = SecureVault::new(&dir);
        vault.init("1234", "999999", b"geheimer-payload").unwrap();

        let contacts_dir = dir.join("real_mode");
        fs::create_dir_all(&contacts_dir).unwrap();

        fs::write(contacts_dir.join("contacts.json"), b"contact-data").unwrap();
        fs::write(
            contacts_dir.join("contacts.json.tmp"),
            b"temporary-contact-data",
        )
        .unwrap();
        fs::write(
            contacts_dir.join("contacts.enc.tmp"),
            b"temporary-encrypted-data",
        )
        .unwrap();
        fs::write(contacts_dir.join("groups.enc"), b"encrypted-group-metadata").unwrap();
        fs::write(
            contacts_dir.join("groups.enc.tmp"),
            b"temporary-encrypted-group-metadata",
        )
        .unwrap();

        // Erzwingt einen Fehler beim zweiten Kontakt-Löschversuch.
        fs::create_dir(contacts_dir.join("contacts.enc")).unwrap();

        let orphan_temp = dir.join(".shadow_vault.bin.0123456789abcdef0123456789abcdef.tmp");
        fs::write(&orphan_temp, b"orphaned-vault-data").unwrap();

        assert!(
            vault.crypto_shred().is_err(),
            "Panic-Wipe muss den Kontakt-Löschfehler melden"
        );

        assert!(!vault.v2_file.exists(), "V2-Vault wurde nicht gelöscht");
        assert!(
            !vault.vault_file.exists(),
            "Legacy-Vault wurde nicht gelöscht"
        );
        assert!(
            !vault.meta_file.exists(),
            "Vault-Metadaten wurden nicht gelöscht"
        );

        assert!(
            !contacts_dir.join("contacts.json.tmp").exists(),
            "Nachfolgende Kontaktdatei wurde nicht gelöscht"
        );
        assert!(
            !contacts_dir.join("contacts.enc.tmp").exists(),
            "Nachfolgende verschlüsselte Kontaktdatei wurde nicht gelöscht"
        );
        assert!(
            !contacts_dir.join("groups.enc").exists(),
            "Verschlüsselte Gruppen-Metadaten wurden nicht gelöscht"
        );
        assert!(
            !contacts_dir.join("groups.enc.tmp").exists(),
            "Temporäre Gruppen-Metadaten wurden nicht gelöscht"
        );
        assert!(
            !orphan_temp.exists(),
            "Temporäre Vault-Datei wurde nicht gelöscht"
        );

        assert!(
            contacts_dir.join("contacts.enc").is_dir(),
            "Fehler-Fixture wurde unerwartet verändert"
        );

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn vault_init_rejects_duplicate_initialization_with_already_initialized() {
        let dir = std::env::temp_dir().join(format!(
            "shadowspeak_vault_dup_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let vault = SecureVault::new(&dir);

        vault
            .init("1234", "999999", b"shadowspeak-v0.1-init")
            .expect("erste Initialisierung soll gelingen");

        let err = vault
            .init("1234", "999999", b"shadowspeak-v0.1-init")
            .expect_err("zweite Initialisierung muss fehlschlagen");

        assert!(matches!(err, VaultError::AlreadyInitialized));

        let _ = std::fs::remove_dir_all(&dir);
    }
}

#[cfg(test)]
mod rekey_tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_vault_dir(label: &str) -> std::path::PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        std::env::temp_dir().join(format!("shadowspeak_rekey_{label}_{nanos}"))
    }

    #[test]
    fn rekey_rejects_wrong_current_pin_and_preserves_vault() {
        let dir = temp_vault_dir("wrong_pin");
        let vault = SecureVault::new(&dir);
        vault.init("1234", "9999", b"geheimer-payload").unwrap();

        let err = vault.rekey_real_pin("0000", "5678", "9999").unwrap_err();
        assert!(matches!(err, VaultError::InvalidPin));

        let outcome = vault.unlock("1234").unwrap();
        match outcome {
            UnlockOutcome::UnlockedReal(data) => assert_eq!(data.as_slice(), b"geheimer-payload"),
            _ => panic!("Erwartet UnlockedReal nach fehlgeschlagenem Re-Key"),
        }

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn rekey_rejects_decoy_pin_without_shredding() {
        let dir = temp_vault_dir("decoy");
        let vault = SecureVault::new(&dir);
        vault.init("1234", "9999", b"geheimer-payload").unwrap();

        let err = vault.rekey_real_pin("9999", "5678", "9999").unwrap_err();
        assert!(matches!(err, VaultError::InvalidPin));
        assert!(vault.exists(), "Decoy-PIN darf den Vault nicht löschen.");

        match vault.unlock("1234").unwrap() {
            UnlockOutcome::UnlockedReal(data) => {
                assert_eq!(data.as_slice(), b"geheimer-payload");
            }
            UnlockOutcome::DecoyTriggered => {
                panic!("Echter PIN wurde fälschlich als Decoy erkannt.");
            }
        }

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn rekey_rotates_real_pin_and_preserves_payload() {
        let dir = temp_vault_dir("ok");
        let vault = SecureVault::new(&dir);
        vault.init("1234", "9999", b"geheimer-payload").unwrap();

        vault.rekey_real_pin("1234", "5678", "9999").unwrap();

        assert!(matches!(vault.unlock("1234"), Err(VaultError::InvalidPin)));
        match vault.unlock("5678").unwrap() {
            UnlockOutcome::UnlockedReal(data) => assert_eq!(data.as_slice(), b"geheimer-payload"),
            _ => panic!("Erwartet UnlockedReal mit neuem PIN"),
        }

        let _ = fs::remove_dir_all(&dir);
    }
}
