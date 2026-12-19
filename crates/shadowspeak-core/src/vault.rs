use argon2::{
    password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString},
    Argon2,
};
use hkdf::Hkdf;
use rand_core::{OsRng, RngCore};
use sha3::Sha3_256;
use std::fs;
use std::path::{Path, PathBuf};
use thiserror::Error;
use zeroize::{Zeroize, ZeroizeOnDrop};

use crate::crypto::{decrypt_aead, encrypt_aead, SessionKey};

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
}

#[derive(Debug, PartialEq, Eq)]
pub enum UnlockOutcome {
    UnlockedReal(Vec<u8>),
    DecoyTriggered,
}

#[derive(Zeroize, ZeroizeOnDrop)]
struct VaultSecrets {
    real_pin_hash: String,
    fake_pin_hash: String,
    master_key: [u8; 32],
}

pub struct SecureVault {
    vault_file: PathBuf,
    meta_file: PathBuf,
}

impl SecureVault {
    pub fn new(base_dir: &Path) -> Self {
        Self {
            vault_file: base_dir.join("shadow_vault.bin"),
            meta_file: base_dir.join("shadow_auth.meta"),
        }
    }

    pub fn exists(&self) -> bool {
        self.meta_file.exists() && self.vault_file.exists()
    }

    pub fn init(
        &self,
        real_pin: &str,
        fake_pin: &str,
        initial_payload: &[u8],
    ) -> Result<(), VaultError> {
        if real_pin.is_empty() || fake_pin.is_empty() || real_pin == fake_pin {
            return Err(VaultError::InvalidPin);
        }
        if let Some(parent) = self.vault_file.parent() {
            fs::create_dir_all(parent)?;
        }
        if let Some(base_dir) = self.vault_file.parent() {
            let contacts = base_dir.join("real_mode").join("contacts.json");
            shred_file(&contacts)?;
            let encrypted_contacts = base_dir.join("real_mode").join("contacts.enc");
            shred_file(&encrypted_contacts)?;
        }

        let real_hash = hash_pin(real_pin)?;
        let fake_hash = hash_pin(fake_pin)?;

        let mut master_key = [0u8; 32];
        OsRng.fill_bytes(&mut master_key);

        let mut secrets = VaultSecrets {
            real_pin_hash: real_hash,
            fake_pin_hash: fake_hash,
            master_key,
        };

        let mut meta_key_bytes = [0u8; 32];
        OsRng.fill_bytes(&mut meta_key_bytes);
        let meta_key = SessionKey(meta_key_bytes);
        meta_key_bytes.zeroize();

        let serialized_hashes = format!("{}\n{}", secrets.real_pin_hash, secrets.fake_pin_hash);
        let encrypted_meta = encrypt_aead(&meta_key, b"vault-meta", serialized_hashes.as_bytes())
            .map_err(|_| VaultError::CryptoError)?;

        let wrap_key = derive_pin_wrapping_key(real_pin, &secrets.real_pin_hash)?;
        let wrapped_master_key =
            encrypt_aead(&wrap_key, b"wrapped-master-key", &secrets.master_key)
                .map_err(|_| VaultError::CryptoError)?;

        if wrapped_master_key.len() > u16::MAX as usize {
            return Err(VaultError::CryptoError);
        }
        let wrap_len = (wrapped_master_key.len() as u16).to_be_bytes();

        let mut meta_blob =
            Vec::with_capacity(32 + 2 + wrapped_master_key.len() + encrypted_meta.len());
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
        secrets.zeroize();
        Ok(())
    }

    pub fn unlock(&self, pin_attempt: &str) -> Result<UnlockOutcome, VaultError> {
        if !self.exists() {
            return Err(VaultError::InvalidPin);
        }

        let mut meta_blob = fs::read(&self.meta_file)?;
        if meta_blob.len() < 34 {
            return Err(VaultError::CryptoError);
        }

        let mut mk_arr = [0u8; 32];
        mk_arr.copy_from_slice(&meta_blob[..32]);
        let meta_key = SessionKey(mk_arr);
        mk_arr.zeroize();

        let wrap_len = u16::from_be_bytes([meta_blob[32], meta_blob[33]]) as usize;
        let wrap_end = 34 + wrap_len;
        if meta_blob.len() < wrap_end {
            return Err(VaultError::CryptoError);
        }

        let mut wrapped_master_key = meta_blob[34..wrap_end].to_vec();
        let mut encrypted_meta = meta_blob[wrap_end..].to_vec();

        let mut plain_hashes_bytes = decrypt_aead(&meta_key, b"vault-meta", &encrypted_meta)
            .map_err(|_| VaultError::CryptoError)?;
        let plain_hashes = String::from_utf8_lossy(&plain_hashes_bytes);
        let mut lines = plain_hashes.lines();
        let mut real_hash = lines.next().ok_or(VaultError::CryptoError)?.to_owned();
        let mut fake_hash = lines.next().ok_or(VaultError::CryptoError)?.to_owned();
        plain_hashes_bytes.zeroize();
        encrypted_meta.zeroize();
        meta_blob.zeroize();

        if verify_pin(pin_attempt, &fake_hash) {
            self.crypto_shred()?;
            wrapped_master_key.zeroize();
            real_hash.zeroize();
            fake_hash.zeroize();
            return Ok(UnlockOutcome::DecoyTriggered);
        }

        if verify_pin(pin_attempt, &real_hash) {
            let wrap_key = derive_pin_wrapping_key(pin_attempt, &real_hash)?;
            let mut raw_master =
                decrypt_aead(&wrap_key, b"wrapped-master-key", &wrapped_master_key).map_err(
                    |_| {
                        wrapped_master_key.zeroize();
                        real_hash.zeroize();
                        fake_hash.zeroize();
                        VaultError::CryptoError
                    },
                )?;
            if raw_master.len() != 32 {
                raw_master.zeroize();
                wrapped_master_key.zeroize();
                real_hash.zeroize();
                fake_hash.zeroize();
                return Err(VaultError::CryptoError);
            }
            let mut master_arr = [0u8; 32];
            master_arr.copy_from_slice(&raw_master);
            raw_master.zeroize();

            let vault_key = SessionKey(master_arr);
            master_arr.zeroize();
            wrapped_master_key.zeroize();

            let mut encrypted_data = fs::read(&self.vault_file)?;
            let decrypted_payload = decrypt_aead(&vault_key, b"vault-data", &encrypted_data)
                .map_err(|_| VaultError::CryptoError)?;
            encrypted_data.zeroize();
            real_hash.zeroize();
            fake_hash.zeroize();
            return Ok(UnlockOutcome::UnlockedReal(decrypted_payload));
        }
        real_hash.zeroize();
        fake_hash.zeroize();
        wrapped_master_key.zeroize();
        Err(VaultError::InvalidPin)
    }

    pub fn crypto_shred(&self) -> Result<(), VaultError> {
        shred_file(&self.vault_file)?;
        shred_file(&self.meta_file)?;
        if let Some(base_dir) = self.vault_file.parent() {
            let contacts = base_dir.join("real_mode").join("contacts.json");
            shred_file(&contacts)?;
            let encrypted_contacts = base_dir.join("real_mode").join("contacts.enc");
            shred_file(&encrypted_contacts)?;
        }
        Ok(())
    }

    pub fn enforce_inactivity_kill(
        &self,
        elapsed_secs: u64,
        max_inactive_secs: u64,
    ) -> Result<bool, VaultError> {
        if elapsed_secs >= max_inactive_secs {
            self.crypto_shred()?;
            return Ok(true);
        }
        Ok(false)
    }
}

fn derive_pin_wrapping_key(pin: &str, pin_hash_context: &str) -> Result<SessionKey, VaultError> {
    let hk = Hkdf::<Sha3_256>::new(Some(pin_hash_context.as_bytes()), pin.as_bytes());
    let mut okm = [0u8; 32];
    hk.expand(b"shadowspeak-v0.1-vault-wrap", &mut okm)
        .map_err(|_| VaultError::CryptoError)?;
    let key = SessionKey(okm);
    okm.zeroize();
    Ok(key)
}

fn shred_file(path: &Path) -> Result<(), VaultError> {
    if !path.exists() {
        return Ok(());
    }
    let len = fs::metadata(path)?.len() as usize;
    let mut random_bytes = vec![0u8; len.max(64)];
    OsRng.fill_bytes(&mut random_bytes);
    write_all_and_sync(path, &random_bytes)?;
    random_bytes.zeroize();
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
    let temp_path = path.with_extension(format!(
        "{}.tmp",
        path.extension().and_then(|v| v.to_str()).unwrap_or("bin")
    ));
    let mut temp_bytes = vec![0u8; 16];
    OsRng.fill_bytes(&mut temp_bytes);
    let nonce_suffix = temp_bytes
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect::<String>();
    temp_bytes.zeroize();
    let temp_path = temp_path.with_file_name(format!(
        ".{}.{}",
        path.file_name().and_then(|v| v.to_str()).unwrap_or("vault"),
        nonce_suffix
    ));
    let mut file = fs::File::create(&temp_path)?;
    use std::io::Write;
    file.write_all(data)?;
    file.sync_all()?;
    drop(file);
    if path.exists() {
        fs::remove_file(path)?;
    }
    fs::rename(&temp_path, path)?;
    if let Some(parent) = path.parent() {
        if let Ok(dir) = fs::File::open(parent) {
            let _ = dir.sync_all();
        }
    }
    Ok(())
}

fn hash_pin(pin: &str) -> Result<String, VaultError> {
    let salt = SaltString::generate(&mut OsRng);
    let argon2 = Argon2::default();
    let hash = argon2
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
