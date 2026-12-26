use chacha20poly1305::{
    aead::{Aead, KeyInit, Payload},
    ChaCha20Poly1305, Nonce,
};
use rand::RngCore;
use std::slice;
use zeroize::{Zeroize, Zeroizing};

use crate::kdf::{derive_key, generate_salt, KDF_OUTPUT_LEN, KDF_SALT_LEN};

pub const BACKUP_MAGIC: &[u8; 4] = b"EPKB";
pub const BACKUP_VERSION: u8 = 1;
pub const BACKUP_NONCE_LEN: usize = 12;
pub const BACKUP_HEADER_LEN: usize = 4 + 1 + 1 + KDF_SALT_LEN + BACKUP_NONCE_LEN;
pub const DOMAIN_BACKUP_EXPORT_V1: &[u8] = b"shadowspeak-backup-export-v1";

pub const ERR_INVALID_ARG: i32 = -1;
pub const ERR_CRYPTO: i32 = -2;
pub const ERR_ALLOC: i32 = -3;

fn build_aad(header: &[u8; BACKUP_HEADER_LEN]) -> Vec<u8> {
    let mut aad = Vec::with_capacity(DOMAIN_BACKUP_EXPORT_V1.len() + BACKUP_HEADER_LEN);
    aad.extend_from_slice(DOMAIN_BACKUP_EXPORT_V1);
    aad.extend_from_slice(header);
    aad
}

pub fn seal_backup(passphrase: &[u8], payload: &[u8]) -> Result<Vec<u8>, i32> {
    if passphrase.is_empty() || payload.is_empty() {
        return Err(ERR_INVALID_ARG);
    }

    let salt = generate_salt();
    let mut nonce_bytes = [0u8; BACKUP_NONCE_LEN];
    rand::rng().fill_bytes(&mut nonce_bytes);

    let mut header = [0u8; BACKUP_HEADER_LEN];
    header[0..4].copy_from_slice(BACKUP_MAGIC);
    header[4] = BACKUP_VERSION;
    header[5] = 0; // flags
    header[6..6 + KDF_SALT_LEN].copy_from_slice(&salt);
    header[6 + KDF_SALT_LEN..BACKUP_HEADER_LEN].copy_from_slice(&nonce_bytes);

    let mut key = Zeroizing::new(derive_key(passphrase, &salt, DOMAIN_BACKUP_EXPORT_V1));
    let cipher = ChaCha20Poly1305::new_from_slice(&key[..KDF_OUTPUT_LEN]).map_err(|_| ERR_CRYPTO)?;
    let nonce = Nonce::from_slice(&nonce_bytes);
    let aad = build_aad(&header);

    let ciphertext = cipher
        .encrypt(nonce, Payload { msg: payload, aad: &aad })
        .map_err(|_| ERR_CRYPTO)?;

    key.zeroize();

    let mut out = Vec::with_capacity(BACKUP_HEADER_LEN + ciphertext.len());
    out.extend_from_slice(&header);
    out.extend_from_slice(&ciphertext);
    Ok(out)
}

pub fn open_backup(passphrase: &[u8], container: &[u8]) -> Result<Vec<u8>, i32> {
    if passphrase.is_empty() || container.len() <= BACKUP_HEADER_LEN {
        return Err(ERR_INVALID_ARG);
    }

    let mut header = [0u8; BACKUP_HEADER_LEN];
    header.copy_from_slice(&container[..BACKUP_HEADER_LEN]);

    if &header[0..4] != BACKUP_MAGIC || header[4] != BACKUP_VERSION || header[5] != 0 {
        return Err(ERR_INVALID_ARG);
    }

    let mut salt = [0u8; KDF_SALT_LEN];
    salt.copy_from_slice(&header[6..6 + KDF_SALT_LEN]);
    let nonce_bytes = &header[6 + KDF_SALT_LEN..BACKUP_HEADER_LEN];

    let mut key = Zeroizing::new(derive_key(passphrase, &salt, DOMAIN_BACKUP_EXPORT_V1));
    let cipher = ChaCha20Poly1305::new_from_slice(&key[..KDF_OUTPUT_LEN]).map_err(|_| ERR_CRYPTO)?;
    let nonce = Nonce::from_slice(nonce_bytes);
    let aad = build_aad(&header);

    let plaintext = cipher
        .decrypt(
            nonce,
            Payload {
                msg: &container[BACKUP_HEADER_LEN..],
                aad: &aad,
            },
        )
        .map_err(|_| ERR_CRYPTO)?;

    key.zeroize();
    Ok(plaintext)
}

/// # Safety
/// Caller must pass valid non-null pointers for `passphrase`, `payload`, `out_ptr`, and `out_len`
/// when `passphrase_len > 0` and `payload_len > 0`. Returned buffer must be freed with
/// `shadowspeak_backup_free`.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_backup_export_alloc(
    passphrase_ptr: *const u8,
    passphrase_len: usize,
    payload_ptr: *const u8,
    payload_len: usize,
    out_ptr: *mut *mut u8,
    out_len: *mut usize,
) -> i32 {
    if passphrase_ptr.is_null()
        || payload_ptr.is_null()
        || out_ptr.is_null()
        || out_len.is_null()
        || passphrase_len == 0
        || payload_len == 0
    {
        return ERR_INVALID_ARG;
    }

    let passphrase = slice::from_raw_parts(passphrase_ptr, passphrase_len);
    let payload = slice::from_raw_parts(payload_ptr, payload_len);

    let container = match seal_backup(passphrase, payload) {
        Ok(buf) => buf,
        Err(code) => return code,
    };

    let len = container.len();
    let boxed = container.into_boxed_slice();
    let raw = Box::into_raw(boxed) as *mut u8;
    if raw.is_null() {
        return ERR_ALLOC;
    }

    *out_ptr = raw;
    *out_len = len;
    0
}

/// # Safety
/// `ptr` must have been allocated by `shadowspeak_backup_export_alloc` with `len`.
#[no_mangle]

#[no_mangle]
pub unsafe extern "C" fn shadowspeak_backup_import_alloc(
    passphrase_ptr: *const u8,
    passphrase_len: usize,
    container_ptr: *const u8,
    container_len: usize,
    out_ptr: *mut *mut u8,
    out_len: *mut usize,
) -> i32 {
    if out_ptr.is_null() || out_len.is_null() {
        return -1;
    }
    *out_ptr = core::ptr::null_mut();
    *out_len = 0;

    if passphrase_ptr.is_null()
        || passphrase_len == 0
        || container_ptr.is_null()
        || container_len == 0
    {
        return -2;
    }

    let passphrase = core::slice::from_raw_parts(passphrase_ptr, passphrase_len);
    let container = core::slice::from_raw_parts(container_ptr, container_len);

    let plain = match open_backup(passphrase, container) {
        Ok(v) => v,
        Err(code) => return code,
    };

    let len = plain.len();
    let mut boxed = plain.into_boxed_slice();
    let ptr = boxed.as_mut_ptr();
    core::mem::forget(boxed);

    *out_ptr = ptr;
    *out_len = len;
    0
}

pub unsafe extern "C" fn shadowspeak_backup_free(ptr: *mut u8, len: usize) {
    if ptr.is_null() || len == 0 {
        return;
    }
    let slice_mut = slice::from_raw_parts_mut(ptr, len);
    slice_mut.zeroize();
    let _ = Box::from_raw(slice::from_raw_parts_mut(ptr, len));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trip_and_tamper_checks() {
        let payload = b"{\"contacts\":[\"alice\"],\"v\":1}";
        let sealed = seal_backup(b"correct-horse-battery", payload).expect("seal");
        let opened = open_backup(b"correct-horse-battery", &sealed).expect("open");
        assert_eq!(opened, payload);

        assert!(open_backup(b"wrong-passphrase", &sealed).is_err());

        let mut tampered_header = sealed.clone();
        tampered_header[5] ^= 0x01;
        assert!(open_backup(b"correct-horse-battery", &tampered_header).is_err());

        let mut tampered_body = sealed.clone();
        let last = tampered_body.len() - 1;
        tampered_body[last] ^= 0x80;
        assert!(open_backup(b"correct-horse-battery", &tampered_body).is_err());
    }

    #[test]
    fn ffi_export_import_round_trip_and_tamper() {
        unsafe {
            let pass = b"correct-horse-battery-staple";
            let payload = br#"{"backup":"ok"}"#;
            let mut out_ptr: *mut u8 = core::ptr::null_mut();
            let mut out_len: usize = 0;

            let rc = shadowspeak_backup_export_alloc(
                pass.as_ptr(),
                pass.len(),
                payload.as_ptr(),
                payload.len(),
                &mut out_ptr,
                &mut out_len,
            );
            assert_eq!(rc, 0);
            assert!(!out_ptr.is_null());
            assert!(out_len > 0);

            let sealed = core::slice::from_raw_parts(out_ptr, out_len).to_vec();
            shadowspeak_backup_free(out_ptr, out_len);

            let mut plain_ptr: *mut u8 = core::ptr::null_mut();
            let mut plain_len: usize = 0;
            let rc_ok = shadowspeak_backup_import_alloc(
                pass.as_ptr(),
                pass.len(),
                sealed.as_ptr(),
                sealed.len(),
                &mut plain_ptr,
                &mut plain_len,
            );
            assert_eq!(rc_ok, 0);
            assert!(!plain_ptr.is_null());
            let plain = core::slice::from_raw_parts(plain_ptr, plain_len).to_vec();
            shadowspeak_backup_free(plain_ptr, plain_len);
            assert_eq!(plain, payload);

            let mut tampered = sealed;
            let last = tampered.len() - 1;
            tampered[last] ^= 0x80;
            let mut bad_ptr: *mut u8 = core::ptr::null_mut();
            let mut bad_len: usize = 0;
            let rc_bad = shadowspeak_backup_import_alloc(
                pass.as_ptr(),
                pass.len(),
                tampered.as_ptr(),
                tampered.len(),
                &mut bad_ptr,
                &mut bad_len,
            );
            assert_ne!(rc_bad, 0);
            assert!(bad_ptr.is_null());
            assert_eq!(bad_len, 0);
        }
    }
}
