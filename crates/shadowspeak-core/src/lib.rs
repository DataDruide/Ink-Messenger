pub mod backup_export;
pub mod crypto;
pub mod signal_session;
pub mod vault;
pub mod vault_v3;
pub mod vault_v3_data_store;
mod vault_v3_session;
pub mod vault_v3_store;

use std::ffi::CStr;
use std::os::raw::c_char;
use std::path::Path;
use std::slice;
use vault::{SecureVault, UnlockOutcome, VaultError, VaultStatus};

use crypto::{decrypt_aead, derive_relay_session_key, encrypt_aead};
use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use zeroize::{Zeroize, Zeroizing};

const MAX_FFI_PAYLOAD_BYTES: u32 = 64 * 1024;

/// # Safety
/// Die drei C-Strings müssen gültig, nullterminiert und lesbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_vault_init(
    base_dir: *const c_char,
    real_pin: *const c_char,
    fake_pin: *const c_char,
) -> i32 {
    if base_dir.is_null() || real_pin.is_null() || fake_pin.is_null() {
        return 0;
    }
    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };
    let Ok(real_str) = (unsafe { CStr::from_ptr(real_pin) }).to_str() else {
        return 0;
    };
    let Ok(fake_str) = (unsafe { CStr::from_ptr(fake_pin) }).to_str() else {
        return 0;
    };

    let vault = SecureVault::new(Path::new(dir_str));
    match vault.init(real_str, fake_str, b"shadowspeak-v0.1-init") {
        Ok(()) => 1,
        Err(VaultError::AlreadyInitialized) => 2,
        Err(_) => 0,
    }
}

/// # Safety
/// Beide C-Strings müssen gültig, nullterminiert und lesbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_vault_unlock(
    base_dir: *const c_char,
    pin: *const c_char,
) -> i32 {
    if base_dir.is_null() || pin.is_null() {
        return 0;
    }
    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };
    let Ok(pin_str) = (unsafe { CStr::from_ptr(pin) }).to_str() else {
        return 0;
    };

    let vault = SecureVault::new(Path::new(dir_str));
    match vault.unlock(pin_str) {
        Ok(UnlockOutcome::UnlockedReal(_)) => 1,
        Ok(UnlockOutcome::DecoyTriggered) => 2,
        _ => 0,
    }
}

/// # Safety
/// base_dir muss auf einen gültigen, nullterminierten und lesbaren C-String zeigen.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_vault_exists(base_dir: *const c_char) -> i32 {
    if base_dir.is_null() {
        return 0;
    }
    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };
    let vault = SecureVault::new(Path::new(dir_str));
    if vault.exists() {
        1
    } else {
        0
    }
}

/// Gibt das Speicherformat des Vaults zurück:
/// 0 = None, 1 = Legacy, 2 = V2, 3 = Corrupt.
///
/// # Safety
/// base_dir muss auf einen gültigen, nullterminierten und lesbaren C-String zeigen.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_vault_status(base_dir: *const c_char) -> i32 {
    if base_dir.is_null() {
        return 3;
    }

    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 3;
    };

    let vault = SecureVault::new(Path::new(dir_str));

    match vault.status() {
        VaultStatus::None => 0,
        VaultStatus::Legacy => 1,
        VaultStatus::V2 => 2,
        VaultStatus::Corrupt => 3,
    }
}

/// Rotiert den echten PIN eines V2-Vaults atomar und baut den Decoy-Slot neu auf.
/// 1 = Erfolg, -1 = ungültiger/falscher PIN oder falscher Status, 0 = Fehler.
///
/// # Safety
/// Alle vier C-Strings müssen gültig, nullterminiert und lesbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_vault_rekey(
    base_dir: *const c_char,
    current_pin: *const c_char,
    new_pin: *const c_char,
    fake_pin: *const c_char,
) -> i32 {
    if base_dir.is_null() || current_pin.is_null() || new_pin.is_null() || fake_pin.is_null() {
        return 0;
    }
    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };
    let Ok(cur_str) = (unsafe { CStr::from_ptr(current_pin) }).to_str() else {
        return 0;
    };
    let Ok(new_str) = (unsafe { CStr::from_ptr(new_pin) }).to_str() else {
        return 0;
    };
    let Ok(fake_str) = (unsafe { CStr::from_ptr(fake_pin) }).to_str() else {
        return 0;
    };

    let mut cur_zero = Zeroizing::new(cur_str.to_owned());
    let mut new_zero = Zeroizing::new(new_str.to_owned());
    let mut fake_zero = Zeroizing::new(fake_str.to_owned());

    let vault = SecureVault::new(Path::new(dir_str));
    let res = vault.rekey_real_pin(&cur_zero, &new_zero, &fake_zero);

    cur_zero.zeroize();
    new_zero.zeroize();
    fake_zero.zeroize();

    match res {
        Ok(()) => 1,
        Err(VaultError::InvalidPin) => -1,
        Err(_) => 0,
    }
}

/// Führt den Crypto-Shred des Vaults und der zugehörigen Kontaktdaten aus.
/// 1 = Erfolg, 0 = Fehler.
///
/// # Safety
/// base_dir muss auf einen gültigen, nullterminierten und lesbaren C-String zeigen.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_vault_crypto_shred(base_dir: *const c_char) -> i32 {
    if base_dir.is_null() {
        return 0;
    }

    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };

    let vault = SecureVault::new(Path::new(dir_str));
    match vault.crypto_shred() {
        Ok(()) => 1,
        Err(_) => 0,
    }
}

/// Migriert einen Legacy-Vault mit echtem und Decoy-PIN.
/// 1 = Erfolg, 0 = Fehler.
///
/// # Safety
/// Alle drei C-Strings müssen gültig, nullterminiert und lesbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_vault_migrate(
    base_dir: *const c_char,
    real_pin: *const c_char,
    fake_pin: *const c_char,
) -> i32 {
    if base_dir.is_null() || real_pin.is_null() || fake_pin.is_null() {
        return 0;
    }

    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };
    let Ok(real_str) = (unsafe { CStr::from_ptr(real_pin) }).to_str() else {
        return 0;
    };
    let Ok(fake_str) = (unsafe { CStr::from_ptr(fake_pin) }).to_str() else {
        return 0;
    };

    let vault = SecureVault::new(Path::new(dir_str));

    match vault.migrate_legacy(real_str, fake_str) {
        Ok(()) => 1,
        Err(_) => 0,
    }
}

/// # Safety
/// password muss ein gültiger nullterminierter C-String sein. output muss für output_capacity Bytes beschreibbar sein und output_len muss auf einen beschreibbaren u32 zeigen.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_screensaver_password_hash(
    password: *const c_char,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if password.is_null() || output.is_null() || output_len.is_null() {
        return 0;
    }
    unsafe {
        *output_len = 0;
    }
    let Ok(password) = unsafe { CStr::from_ptr(password) }.to_str() else {
        return 0;
    };
    let mut encoded_hash = Zeroizing::new(match vault::hash_screensaver_password(password) {
        Ok(encoded_hash) => encoded_hash,
        Err(vault::VaultError::InvalidPin) => return -1,
        Err(_) => return -2,
    });
    let encoded_bytes = encoded_hash.as_bytes();
    if encoded_bytes.len() > output_capacity as usize {
        return -3;
    }
    unsafe {
        std::ptr::copy_nonoverlapping(encoded_bytes.as_ptr(), output, encoded_bytes.len());
        *output_len = encoded_bytes.len() as u32;
    }
    encoded_hash.zeroize();
    1
}

/// # Safety
/// password und encoded_hash müssen gültige, nullterminierte und lesbare C-Strings sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_screensaver_password_verify(
    password: *const c_char,
    encoded_hash: *const c_char,
) -> i32 {
    if password.is_null() || encoded_hash.is_null() {
        return 0;
    }
    let Ok(password) = unsafe { CStr::from_ptr(password) }.to_str() else {
        return 0;
    };
    let Ok(encoded_hash) = unsafe { CStr::from_ptr(encoded_hash) }.to_str() else {
        return 0;
    };
    if vault::verify_screensaver_password(password, encoded_hash) {
        1
    } else {
        0
    }
}

/// Liefert den öffentlichen Ed25519-Geräteschlüssel.
///
/// # Safety
/// identity_seed muss auf genau 32 lesbare Bytes zeigen.
/// output muss mindestens 32 beschreibbare Bytes enthalten.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_device_identity_public(
    identity_seed: *const u8,
    seed_len: u32,
    output: *mut u8,
    output_capacity: u32,
) -> i32 {
    if output.is_null() || output_capacity < 32 {
        return 0;
    }

    unsafe {
        std::ptr::write_bytes(output, 0, 32);
    }

    if identity_seed.is_null() || seed_len != 32 {
        return 0;
    }

    let seed = unsafe { slice::from_raw_parts(identity_seed, 32) };

    let Ok(signing_key) = crypto::derive_device_signing_key(seed) else {
        return 0;
    };

    let public_key = signing_key.verifying_key();

    unsafe {
        std::ptr::copy_nonoverlapping(public_key.as_bytes().as_ptr(), output, 32);
    }

    1
}

/// Signiert eine Backend-Challenge oder einen Enrollment-Nachweis.
///
/// # Safety
/// identity_seed muss auf 32 lesbare Bytes zeigen.
/// message muss message_len lesbare Bytes enthalten.
/// output muss mindestens 64 beschreibbare Bytes enthalten.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_device_identity_sign(
    identity_seed: *const u8,
    seed_len: u32,
    message: *const u8,
    message_len: u32,
    output: *mut u8,
    output_capacity: u32,
) -> i32 {
    if output.is_null() || output_capacity < 64 {
        return 0;
    }

    unsafe {
        std::ptr::write_bytes(output, 0, 64);
    }

    if identity_seed.is_null()
        || seed_len != 32
        || message.is_null()
        || message_len == 0
        || message_len > MAX_FFI_PAYLOAD_BYTES
    {
        return 0;
    }

    let seed = unsafe { slice::from_raw_parts(identity_seed, 32) };
    let message_bytes = unsafe { slice::from_raw_parts(message, message_len as usize) };

    let Ok(signing_key) = crypto::derive_device_signing_key(seed) else {
        return 0;
    };

    let signature = signing_key.sign(message_bytes);

    unsafe {
        std::ptr::copy_nonoverlapping(signature.to_bytes().as_ptr(), output, 64);
    }

    1
}

/// Prüft eine Ed25519-Gerätesignatur.
///
/// # Safety
/// public_key muss 32, signature 64 und message message_len
/// lesbare Bytes enthalten.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_device_identity_verify(
    public_key: *const u8,
    public_key_len: u32,
    signature: *const u8,
    signature_len: u32,
    message: *const u8,
    message_len: u32,
) -> i32 {
    if public_key.is_null()
        || public_key_len != 32
        || signature.is_null()
        || signature_len != 64
        || message.is_null()
        || message_len == 0
        || message_len > MAX_FFI_PAYLOAD_BYTES
    {
        return 0;
    }

    let public_bytes = unsafe { slice::from_raw_parts(public_key, 32) };
    let signature_bytes = unsafe { slice::from_raw_parts(signature, 64) };
    let message_bytes = unsafe { slice::from_raw_parts(message, message_len as usize) };

    let Ok(public_key) = VerifyingKey::from_bytes(&public_bytes.try_into().unwrap_or([0u8; 32]))
    else {
        return 0;
    };

    let Ok(signature) = ed25519_dalek::Signature::from_slice(signature_bytes) else {
        return 0;
    };

    if public_key.verify(message_bytes, &signature).is_ok() {
        1
    } else {
        0
    }
}

fn derive_identity(signing_secret: &str, context: &str) -> Result<SigningKey, crypto::CryptoError> {
    let key = derive_relay_session_key(signing_secret, context)?;
    Ok(SigningKey::from_bytes(&key.0))
}

/// # Safety
/// `pin` und `context` müssen gültige, nullterminierte C-Strings sein.
/// `output` muss für mindestens 32 Bytes beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_identity_public(
    pin: *const c_char,
    context: *const c_char,
    output: *mut u8,
    output_capacity: u32,
) -> i32 {
    if pin.is_null() || context.is_null() || output.is_null() || output_capacity < 32 {
        return 0;
    }
    let Ok(pin_str) = unsafe { CStr::from_ptr(pin) }.to_str() else {
        return 0;
    };
    let Ok(context_str) = unsafe { CStr::from_ptr(context) }.to_str() else {
        return 0;
    };
    let Ok(signing_key) = derive_identity(pin_str, context_str) else {
        return 0;
    };
    let public_key = signing_key.verifying_key();
    unsafe {
        std::ptr::copy_nonoverlapping(public_key.as_bytes().as_ptr(), output, 32);
    }
    1
}

/// # Safety
/// `pin` und `context` müssen gültige, nullterminierte C-Strings sein.
/// `message` muss für `message_len` Bytes lesbar und `output` für
/// mindestens 64 Bytes beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_identity_sign(
    pin: *const c_char,
    context: *const c_char,
    message: *const u8,
    message_len: u32,
    output: *mut u8,
    output_capacity: u32,
) -> i32 {
    if message_len == 0 || message_len > MAX_FFI_PAYLOAD_BYTES {
        return 0;
    }
    if pin.is_null()
        || context.is_null()
        || message.is_null()
        || output.is_null()
        || output_capacity < 64
    {
        return 0;
    }
    let Ok(pin_str) = unsafe { CStr::from_ptr(pin) }.to_str() else {
        return 0;
    };
    let Ok(context_str) = unsafe { CStr::from_ptr(context) }.to_str() else {
        return 0;
    };
    let message_bytes = unsafe { slice::from_raw_parts(message, message_len as usize) };
    let Ok(signing_key) = derive_identity(pin_str, context_str) else {
        return 0;
    };
    let signature = signing_key.sign(message_bytes);
    unsafe {
        std::ptr::copy_nonoverlapping(signature.to_bytes().as_ptr(), output, 64);
    }
    1
}

/// # Safety
/// `public_key` muss für 32 Bytes, `signature` für 64 Bytes und
/// `message` für `message_len` Bytes lesbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_identity_verify(
    public_key: *const u8,
    public_key_len: u32,
    signature: *const u8,
    signature_len: u32,
    message: *const u8,
    message_len: u32,
) -> i32 {
    if message_len == 0 || message_len > MAX_FFI_PAYLOAD_BYTES {
        return 0;
    }
    if public_key.is_null()
        || public_key_len != 32
        || signature.is_null()
        || signature_len != 64
        || message.is_null()
    {
        return 0;
    }
    let public_bytes = unsafe { slice::from_raw_parts(public_key, 32) };
    let Ok(public_key) = VerifyingKey::from_bytes(&public_bytes.try_into().unwrap_or([0u8; 32]))
    else {
        return 0;
    };
    let signature_bytes = unsafe { slice::from_raw_parts(signature, 64) };
    let Ok(signature) = ed25519_dalek::Signature::from_slice(signature_bytes) else {
        return 0;
    };
    let message_bytes = unsafe { slice::from_raw_parts(message, message_len as usize) };
    if public_key.verify(message_bytes, &signature).is_ok() {
        1
    } else {
        0
    }
}

#[no_mangle]
pub extern "C" fn shadowspeak_hybrid_create_keypair() -> usize {
    let keypair = crypto::HybridKeypair::generate();
    Box::into_raw(Box::new(keypair)) as usize
}

/// # Safety
/// `handle` muss von `shadowspeak_hybrid_create_keypair` stammen,
/// noch gültig und noch nicht freigegeben sein. Während des Freigebens
/// darf kein anderer Zugriff auf diesen Handle stattfinden.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_hybrid_free_keypair(handle: usize) {
    if handle == 0 {
        return;
    }
    unsafe {
        drop(Box::from_raw(handle as *mut crypto::HybridKeypair));
    }
}

/// # Safety
/// `handle` muss ein gültiger, noch nicht freigegebener Hybrid-Keypair-Handle
/// sein. `output` muss für mindestens 1600 Bytes beschreibbar sein.
/// Während des Aufrufs darf der Handle nicht parallel verändert oder
/// freigegeben werden.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_hybrid_public_bundle(
    handle: usize,
    output: *mut u8,
    output_capacity: u32,
) -> i32 {
    if handle == 0 || output.is_null() || output_capacity < 1600 {
        return 0;
    }
    let keypair = unsafe { &*(handle as *const crypto::HybridKeypair) };
    let bundle = keypair.public_bundle();
    unsafe {
        std::ptr::copy_nonoverlapping(bundle.x25519_public.as_ptr(), output, 32);
        std::ptr::copy_nonoverlapping(
            bundle.pq_encaps_bytes.as_ptr(),
            output.add(32),
            bundle.pq_encaps_bytes.len(),
        );
    }
    1
}

/// # Safety
/// `peer_bundle` muss für 1600 Bytes lesbar sein.
/// `handshake_output` muss für mindestens 1600 Bytes,
/// `session_output` für mindestens 32 Bytes und
/// `handshake_len_output` für einen `u32` beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_hybrid_encapsulate(
    peer_bundle: *const u8,
    peer_bundle_len: u32,
    handshake_output: *mut u8,
    handshake_output_capacity: u32,
    session_output: *mut u8,
    session_output_capacity: u32,
    handshake_len_output: *mut u32,
) -> i32 {
    if !handshake_len_output.is_null() {
        unsafe {
            *handshake_len_output = 0;
        }
    }

    if peer_bundle.is_null()
        || peer_bundle_len != 1600
        || handshake_output.is_null()
        || handshake_output_capacity < 1600
        || session_output.is_null()
        || session_output_capacity < 32
        || handshake_len_output.is_null()
    {
        return 0;
    }
    let peer_bytes = unsafe { slice::from_raw_parts(peer_bundle, peer_bundle_len as usize) };
    let Ok(x25519_public) = peer_bytes[..32].try_into() else {
        return 0;
    };
    let peer = crypto::HybridPublicBundle {
        x25519_public,
        pq_encaps_bytes: peer_bytes[32..].to_vec(),
    };
    let Ok((handshake, session_key)) = crypto::HybridKeypair::encapsulate_to(&peer) else {
        return 0;
    };
    let session_key = Zeroizing::new(session_key);
    unsafe {
        std::ptr::copy_nonoverlapping(
            handshake.x25519_ephemeral_public.as_ptr(),
            handshake_output,
            32,
        );
        std::ptr::copy_nonoverlapping(
            handshake.pq_ciphertext.as_ptr(),
            handshake_output.add(32),
            handshake.pq_ciphertext.len(),
        );
        std::ptr::copy_nonoverlapping(session_key.0.as_ptr(), session_output, 32);
        *handshake_len_output = (32 + handshake.pq_ciphertext.len()) as u32;
    }
    1
}

/// # Safety
/// `handle` muss ein gültiger, noch nicht freigegebener Hybrid-Keypair-Handle
/// sein. `handshake` muss für 1600 Bytes lesbar und `session_output`
/// für mindestens 32 Bytes beschreibbar sein. Während des Aufrufs darf
/// der Handle nicht parallel verändert oder freigegeben werden.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_hybrid_decapsulate(
    handle: usize,
    handshake: *const u8,
    handshake_len: u32,
    session_output: *mut u8,
    session_output_capacity: u32,
) -> i32 {
    if handle == 0
        || handshake.is_null()
        || handshake_len != 1600
        || session_output.is_null()
        || session_output_capacity < 32
    {
        return 0;
    }
    let keypair = unsafe { &*(handle as *const crypto::HybridKeypair) };
    let handshake_bytes = unsafe { slice::from_raw_parts(handshake, handshake_len as usize) };
    let Ok(x25519_ephemeral_public) = handshake_bytes[..32].try_into() else {
        return 0;
    };
    let message = crypto::HybridHandshakeMessage {
        x25519_ephemeral_public,
        pq_ciphertext: handshake_bytes[32..].to_vec(),
    };
    let Ok(session_key) = keypair.decapsulate_from(&message) else {
        return 0;
    };
    let session_key = Zeroizing::new(session_key);
    unsafe {
        std::ptr::copy_nonoverlapping(session_key.0.as_ptr(), session_output, 32);
    }
    1
}

/// # Safety
/// `hybrid_session_key` und `invite_secret` müssen jeweils für 32 Bytes,
/// `handshake_id` für 16 Bytes lesbar sein. `channel_id` muss auf einen
/// gültigen, nullterminierten C-String zeigen. `output` muss für mindestens
/// 32 Bytes beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_hybrid_bind_invite_secret(
    hybrid_session_key: *const u8,
    invite_secret: *const u8,
    channel_id: *const c_char,
    handshake_id: *const u8,
    output: *mut u8,
    output_capacity: u32,
) -> i32 {
    if hybrid_session_key.is_null()
        || invite_secret.is_null()
        || channel_id.is_null()
        || handshake_id.is_null()
        || output.is_null()
        || output_capacity < 32
    {
        return 0;
    }
    let Ok(channel_id) = unsafe { CStr::from_ptr(channel_id) }.to_str() else {
        return 0;
    };

    let mut hybrid_key_bytes = zeroize::Zeroizing::new([0u8; 32]);
    let mut invite_secret_bytes = zeroize::Zeroizing::new([0u8; 32]);
    let mut handshake_id_bytes = zeroize::Zeroizing::new([0u8; 16]);

    hybrid_key_bytes.copy_from_slice(unsafe { slice::from_raw_parts(hybrid_session_key, 32) });
    invite_secret_bytes.copy_from_slice(unsafe { slice::from_raw_parts(invite_secret, 32) });
    handshake_id_bytes.copy_from_slice(unsafe { slice::from_raw_parts(handshake_id, 16) });

    let hybrid_key = crypto::SessionKey(*hybrid_key_bytes);
    let Ok(bound_key) = crypto::derive_invite_bound_session_key(
        &hybrid_key,
        &invite_secret_bytes,
        channel_id,
        &handshake_id_bytes,
    ) else {
        return 0;
    };

    unsafe {
        std::ptr::copy_nonoverlapping(bound_key.0.as_ptr(), output, 32);
    }
    1
}

/// # Safety
/// `join_secret`, `channel_id` und `aad` müssen gültige nullterminierte
/// C-Strings sein. `plaintext` muss für `plaintext_len` Bytes lesbar sein.
/// `output` muss für `output_capacity` Bytes und `output_len` für einen
/// `u32` beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_relay_encrypt(
    join_secret: *const c_char,
    channel_id: *const c_char,
    aad: *const c_char,
    plaintext: *const u8,
    plaintext_len: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe {
            *output_len = 0;
        }
    }

    if plaintext_len == 0 || plaintext_len > MAX_FFI_PAYLOAD_BYTES {
        return 0;
    }
    if join_secret.is_null()
        || channel_id.is_null()
        || aad.is_null()
        || plaintext.is_null()
        || output.is_null()
        || output_len.is_null()
    {
        return 0;
    }

    let Ok(secret) = unsafe { CStr::from_ptr(join_secret) }.to_str() else {
        return 0;
    };
    let Ok(channel) = unsafe { CStr::from_ptr(channel_id) }.to_str() else {
        return 0;
    };
    let Ok(aad_str) = unsafe { CStr::from_ptr(aad) }.to_str() else {
        return 0;
    };
    let plaintext_bytes = unsafe { slice::from_raw_parts(plaintext, plaintext_len as usize) };

    let Ok(key) = derive_relay_session_key(secret, channel) else {
        return 0;
    };
    let Ok(mut encrypted) = encrypt_aead(&key, aad_str.as_bytes(), plaintext_bytes) else {
        return 0;
    };
    if encrypted.len() > output_capacity as usize {
        encrypted.zeroize();
        return 0;
    }

    unsafe {
        std::ptr::copy_nonoverlapping(encrypted.as_ptr(), output, encrypted.len());
        *output_len = encrypted.len() as u32;
    }
    encrypted.zeroize();
    1
}

/// # Safety
/// `join_secret`, `channel_id` und `aad` müssen gültige nullterminierte
/// C-Strings sein. `ciphertext` muss für `ciphertext_len` Bytes lesbar sein.
/// `output` muss für `output_capacity` Bytes und `output_len` für einen
/// `u32` beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_relay_decrypt(
    join_secret: *const c_char,
    channel_id: *const c_char,
    aad: *const c_char,
    ciphertext: *const u8,
    ciphertext_len: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe {
            *output_len = 0;
        }
    }

    if ciphertext_len == 0 || ciphertext_len > MAX_FFI_PAYLOAD_BYTES + 28 {
        return 0;
    }
    if join_secret.is_null()
        || channel_id.is_null()
        || aad.is_null()
        || ciphertext.is_null()
        || output.is_null()
        || output_len.is_null()
    {
        return 0;
    }

    let Ok(secret) = unsafe { CStr::from_ptr(join_secret) }.to_str() else {
        return 0;
    };
    let Ok(channel) = unsafe { CStr::from_ptr(channel_id) }.to_str() else {
        return 0;
    };
    let Ok(aad_str) = unsafe { CStr::from_ptr(aad) }.to_str() else {
        return 0;
    };
    let ciphertext_bytes = unsafe { slice::from_raw_parts(ciphertext, ciphertext_len as usize) };

    let Ok(key) = derive_relay_session_key(secret, channel) else {
        return 0;
    };
    let Ok(decrypted) =
        decrypt_aead(&key, aad_str.as_bytes(), ciphertext_bytes).map(Zeroizing::new)
    else {
        return 0;
    };
    if decrypted.len() > output_capacity as usize {
        return 0;
    }

    unsafe {
        std::ptr::copy_nonoverlapping(decrypted.as_ptr(), output, decrypted.len());
        *output_len = decrypted.len() as u32;
    }
    1
}

/// # Safety
/// `session_key` muss für 32 Bytes lesbar sein. `aad` muss ein gültiger,
/// nullterminierter C-String sein. `plaintext` muss für `plaintext_len`
/// Bytes lesbar sein. `output` muss für `output_capacity` Bytes und
/// `output_len` für einen `u32` beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_session_encrypt(
    session_key: *const u8,
    aad: *const c_char,
    plaintext: *const u8,
    plaintext_len: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe {
            *output_len = 0;
        }
    }

    if plaintext_len == 0 || plaintext_len > MAX_FFI_PAYLOAD_BYTES {
        return 0;
    }
    if session_key.is_null()
        || aad.is_null()
        || plaintext.is_null()
        || output.is_null()
        || output_len.is_null()
    {
        return 0;
    }
    let Ok(aad_str) = unsafe { CStr::from_ptr(aad) }.to_str() else {
        return 0;
    };
    let key_bytes = unsafe { slice::from_raw_parts(session_key, 32) };
    let mut key_arr = Zeroizing::new([0u8; 32]);
    key_arr.copy_from_slice(key_bytes);
    let key = crypto::SessionKey(*key_arr);
    let plaintext_bytes = unsafe { slice::from_raw_parts(plaintext, plaintext_len as usize) };
    let Ok(mut encrypted) = encrypt_aead(&key, aad_str.as_bytes(), plaintext_bytes) else {
        return 0;
    };
    if encrypted.len() > output_capacity as usize {
        encrypted.zeroize();
        return 0;
    }
    unsafe {
        std::ptr::copy_nonoverlapping(encrypted.as_ptr(), output, encrypted.len());
        *output_len = encrypted.len() as u32;
    }
    encrypted.zeroize();
    1
}

/// # Safety
/// `session_key` muss für 32 Bytes lesbar sein. `aad` muss ein gültiger,
/// nullterminierter C-String sein. `ciphertext` muss für `ciphertext_len`
/// Bytes lesbar sein. `output` muss für `output_capacity` Bytes und
/// `output_len` für einen `u32` beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_session_decrypt(
    session_key: *const u8,
    aad: *const c_char,
    ciphertext: *const u8,
    ciphertext_len: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe {
            *output_len = 0;
        }
    }

    if ciphertext_len == 0 || ciphertext_len > MAX_FFI_PAYLOAD_BYTES + 28 {
        return 0;
    }
    if session_key.is_null()
        || aad.is_null()
        || ciphertext.is_null()
        || output.is_null()
        || output_len.is_null()
    {
        return 0;
    }
    let Ok(aad_str) = unsafe { CStr::from_ptr(aad) }.to_str() else {
        return 0;
    };
    let key_bytes = unsafe { slice::from_raw_parts(session_key, 32) };
    let mut key_arr = Zeroizing::new([0u8; 32]);
    key_arr.copy_from_slice(key_bytes);
    let key = crypto::SessionKey(*key_arr);
    let ciphertext_bytes = unsafe { slice::from_raw_parts(ciphertext, ciphertext_len as usize) };
    let Ok(decrypted) =
        decrypt_aead(&key, aad_str.as_bytes(), ciphertext_bytes).map(Zeroizing::new)
    else {
        return 0;
    };
    if decrypted.len() > output_capacity as usize {
        return 0;
    }
    unsafe {
        std::ptr::copy_nonoverlapping(decrypted.as_ptr(), output, decrypted.len());
        *output_len = decrypted.len() as u32;
    }
    1
}

/// # Safety
/// `current_key` muss für 32 Bytes lesbar sein.
/// `next_key_output` muss für mindestens 32 Bytes beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_session_ratchet(
    current_key: *const u8,
    next_key_output: *mut u8,
    next_key_capacity: u32,
) -> i32 {
    if current_key.is_null() || next_key_output.is_null() || next_key_capacity < 32 {
        return 0;
    }
    let current_bytes = unsafe { slice::from_raw_parts(current_key, 32) };
    let mut current_arr = Zeroizing::new([0u8; 32]);
    current_arr.copy_from_slice(current_bytes);
    let mut key = crypto::SessionKey(*current_arr);
    if crypto::rotate_key(&mut key).is_err() {
        return 0;
    }
    unsafe {
        std::ptr::copy_nonoverlapping(key.0.as_ptr(), next_key_output, 32);
    }
    1
}

// -----------------------------------------------------------------------------
// ShadowSpeak Vault V3 – FFI
// 1 = Erfolg, 2 = bereits vorhanden bzw. Decoy, 0 = Fehler.

const MAX_V3_FFI_DATA_BYTES: usize = 16 * 1024 * 1024;
const V3_HANDLE_BYTES: usize = 16;

/// Erstellt einen V3-Vault, ohne einen vorhandenen Vault zu überschreiben.
///
/// # Safety
/// C-Strings müssen gültig und nullterminiert sein. payload muss
/// payload_len lesbare Bytes enthalten, sofern payload_len > 0 ist.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_vault_init(
    base_dir: *const c_char,
    real_pin: *const c_char,
    decoy_pin: *const c_char,
    payload: *const u8,
    payload_len: u32,
) -> i32 {
    if base_dir.is_null()
        || real_pin.is_null()
        || decoy_pin.is_null()
        || payload_len as usize > MAX_V3_FFI_DATA_BYTES
        || (payload_len > 0 && payload.is_null())
    {
        return 0;
    }

    let Ok(dir) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };
    let Ok(real) = (unsafe { CStr::from_ptr(real_pin) }).to_str() else {
        return 0;
    };
    let Ok(decoy) = (unsafe { CStr::from_ptr(decoy_pin) }).to_str() else {
        return 0;
    };

    let payload = if payload_len == 0 {
        &[]
    } else {
        unsafe { slice::from_raw_parts(payload, payload_len as usize) }
    };

    let real = Zeroizing::new(real.to_owned());
    let decoy = Zeroizing::new(decoy.to_owned());

    let Ok(blob) = vault_v3::build_v3_blob(&real, &decoy, payload) else {
        return 0;
    };

    let store = vault_v3_store::VaultV3Store::new(Path::new(dir));
    match store.save_new(&blob) {
        Ok(()) => 1,
        Err(vault_v3_store::VaultV3StoreError::Io(error))
            if error.kind() == std::io::ErrorKind::AlreadyExists =>
        {
            2
        }
        Err(_) => 0,
    }
}

/// Echter Unlock liefert einen zufälligen 16-Byte-Session-Handle.
/// Decoy liefert 2 und lässt den Handle auf null.
///
/// # Safety
/// base_dir und pin müssen gültige C-Strings sein. handle_output muss
/// mindestens 16 beschreibbare Bytes enthalten.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_vault_unlock(
    base_dir: *const c_char,
    pin: *const c_char,
    handle_output: *mut u8,
    handle_capacity: u32,
) -> i32 {
    if !handle_output.is_null() && handle_capacity >= V3_HANDLE_BYTES as u32 {
        unsafe { std::ptr::write_bytes(handle_output, 0, V3_HANDLE_BYTES) };
    }

    if base_dir.is_null()
        || pin.is_null()
        || handle_output.is_null()
        || handle_capacity < V3_HANDLE_BYTES as u32
    {
        return 0;
    }

    let Ok(dir) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };
    let Ok(pin) = (unsafe { CStr::from_ptr(pin) }).to_str() else {
        return 0;
    };
    let pin = Zeroizing::new(pin.to_owned());

    let store = vault_v3_store::VaultV3Store::new(Path::new(dir));
    let Ok(blob) = store.load() else {
        return 0;
    };

    match vault_v3::unlock_v3_material(&blob, &pin) {
        Ok(vault_v3::VaultV3SessionUnlock::Real(material)) => {
            let Ok(handle) = vault_v3_session::register(material) else {
                return 0;
            };
            unsafe {
                std::ptr::copy_nonoverlapping(handle.as_ptr(), handle_output, V3_HANDLE_BYTES);
            }
            1
        }
        Ok(vault_v3::VaultV3SessionUnlock::DecoyTriggered) => 2,
        Err(_) => 0,
    }
}

/// Prüft den Zustand des V3-Vaults.
/// Rückgabe: 0 = nicht vorhanden, 1 = gültig vorhanden, 2 = beschädigt/Fehler.
///
/// # Safety
/// base_dir muss ein gültiger, nullterminierter C-String sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_vault_status(base_dir: *const c_char) -> i32 {
    if base_dir.is_null() {
        return 2;
    }

    let Ok(dir) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 2;
    };

    let store = vault_v3_store::VaultV3Store::new(Path::new(dir));

    match store.status() {
        vault_v3_store::VaultV3StoreStatus::None => 0,
        vault_v3_store::VaultV3StoreStatus::Present => 1,
        vault_v3_store::VaultV3StoreStatus::Corrupt => 2,
    }
}

/// Entfernt ausschließlich die V3-Vault-Datei.
/// Aktive Sessions müssen vor dem Aufruf separat invalidiert werden.
///
/// # Safety
/// base_dir muss ein gültiger, nullterminierter C-String sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_vault_remove(base_dir: *const c_char) -> i32 {
    if base_dir.is_null() {
        return 0;
    }

    let Ok(dir) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };

    let store = vault_v3_store::VaultV3Store::new(Path::new(dir));

    match store.remove() {
        Ok(()) => 1,
        Err(_) => 0,
    }
}

/// Liest den entschlüsselten Payload einer aktiven V3-Session.
/// Rückgabe: 1 = Erfolg, 0 = Fehler, -1 = Ausgabepuffer zu klein.
///
/// # Safety
/// handle zeigt auf 16 lesbare Bytes, output auf output_capacity
/// beschreibbare Bytes und output_len auf einen beschreibbaren u32.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_session_read_payload(
    handle: *const u8,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe { *output_len = 0 };
    }
    if handle.is_null() || output.is_null() || output_len.is_null() {
        return 0;
    }

    let mut session_handle = [0u8; V3_HANDLE_BYTES];
    unsafe {
        std::ptr::copy_nonoverlapping(handle, session_handle.as_mut_ptr(), V3_HANDLE_BYTES);
    }

    let Ok(payload) = vault_v3_session::read_payload(&session_handle) else {
        return 0;
    };

    if payload.len() > output_capacity as usize {
        return -1;
    }

    if !payload.is_empty() {
        unsafe {
            std::ptr::copy_nonoverlapping(payload.as_ptr(), output, payload.len());
        }
    }

    unsafe { *output_len = payload.len() as u32 };
    1
}

/// Verschlüsselt Daten mit dem Contacts- oder Groups-Schlüssel.
/// domain: 1 = Contacts, 2 = Groups.
///
/// # Safety
/// handle zeigt auf 16 lesbare Bytes; plaintext auf plaintext_len lesbare
/// Bytes; output auf output_capacity beschreibbare Bytes; output_len auf u32.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_session_encrypt(
    handle: *const u8,
    domain: u32,
    plaintext: *const u8,
    plaintext_len: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe { *output_len = 0 };
    }

    if handle.is_null()
        || output.is_null()
        || output_len.is_null()
        || plaintext_len as usize > MAX_V3_FFI_DATA_BYTES
        || (plaintext_len > 0 && plaintext.is_null())
    {
        return 0;
    }

    let domain = match domain {
        1 => vault_v3_session::VaultV3DataDomain::Contacts,
        2 => vault_v3_session::VaultV3DataDomain::Groups,
        3 => vault_v3_session::VaultV3DataDomain::Profile,
        _ => return 0,
    };

    let mut session_handle = [0u8; V3_HANDLE_BYTES];
    unsafe {
        std::ptr::copy_nonoverlapping(handle, session_handle.as_mut_ptr(), V3_HANDLE_BYTES);
    }

    let plaintext = if plaintext_len == 0 {
        &[]
    } else {
        unsafe { slice::from_raw_parts(plaintext, plaintext_len as usize) }
    };

    let Ok(mut encrypted) = vault_v3_session::encrypt(&session_handle, domain, plaintext) else {
        return 0;
    };

    if encrypted.len() > output_capacity as usize {
        encrypted.zeroize();
        return -1;
    }

    unsafe {
        std::ptr::copy_nonoverlapping(encrypted.as_ptr(), output, encrypted.len());
        *output_len = encrypted.len() as u32;
    }

    encrypted.zeroize();
    1
}

/// Entschlüsselt Contacts- oder Groups-Daten.
/// domain: 1 = Contacts, 2 = Groups.
///
/// # Safety
/// handle zeigt auf 16 lesbare Bytes; encrypted auf encrypted_len lesbare
/// Bytes; output auf output_capacity beschreibbare Bytes; output_len auf u32.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_session_decrypt(
    handle: *const u8,
    domain: u32,
    encrypted: *const u8,
    encrypted_len: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe { *output_len = 0 };
    }

    if handle.is_null()
        || encrypted.is_null()
        || output.is_null()
        || output_len.is_null()
        || encrypted_len as usize > MAX_V3_FFI_DATA_BYTES + 28
    {
        return 0;
    }

    let domain = match domain {
        1 => vault_v3_session::VaultV3DataDomain::Contacts,
        2 => vault_v3_session::VaultV3DataDomain::Groups,
        3 => vault_v3_session::VaultV3DataDomain::Profile,
        _ => return 0,
    };

    let mut session_handle = [0u8; V3_HANDLE_BYTES];
    unsafe {
        std::ptr::copy_nonoverlapping(handle, session_handle.as_mut_ptr(), V3_HANDLE_BYTES);
    }

    let encrypted = unsafe { slice::from_raw_parts(encrypted, encrypted_len as usize) };

    let Ok(plaintext) = vault_v3_session::decrypt(&session_handle, domain, encrypted) else {
        return 0;
    };

    if plaintext.len() > output_capacity as usize {
        return -1;
    }

    if !plaintext.is_empty() {
        unsafe {
            std::ptr::copy_nonoverlapping(plaintext.as_ptr(), output, plaintext.len());
        }
    }

    unsafe { *output_len = plaintext.len() as u32 };
    1
}

/// Schließt eine einzelne V3-Session.
///
/// # Safety
/// handle zeigt auf 16 lesbare Bytes.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_session_close(handle: *const u8) -> i32 {
    if handle.is_null() {
        return 0;
    }

    let mut session_handle = [0u8; V3_HANDLE_BYTES];
    unsafe {
        std::ptr::copy_nonoverlapping(handle, session_handle.as_mut_ptr(), V3_HANDLE_BYTES);
    }

    let res = match vault_v3_session::close(&session_handle) {
        Ok(()) => 1,
        Err(_) => 0,
    };
    session_handle.zeroize();
    res
}

/// Invalidiert alle aktiven V3-Sessions, z. B. beim Sperren oder Beenden.
#[no_mangle]
pub extern "C" fn shadowspeak_v3_sessions_invalidate_all() -> i32 {
    match vault_v3_session::invalidate_all() {
        Ok(()) => 1,
        Err(_) => 0,
    }
}

/// Maximale Größe eines verschlüsselten V3-Datensatzes.
const MAX_V3_DATA_CIPHERTEXT_BYTES: usize = 16 * 1024 * 1024 + 28;

fn v3_data_domain_from_ffi(domain: u32) -> Option<vault_v3_data_store::V3DataDomain> {
    match domain {
        1 => Some(vault_v3_data_store::V3DataDomain::Contacts),
        2 => Some(vault_v3_data_store::V3DataDomain::Groups),
        3 => Some(vault_v3_data_store::V3DataDomain::Profile),
        _ => None,
    }
}

/// Liest einen verschlüsselten V3-Datensatz.
///
/// Rückgabewerte:
///  1 = Datensatz erfolgreich gelesen
///  2 = Datensatz existiert nicht
///  0 = Fehler oder ungültige Eingabe
/// -1 = Ausgabepuffer zu klein
///
/// # Safety
/// base_dir muss ein gültiger nullterminierter C-String sein.
/// handle zeigt auf 16 lesbare Bytes.
/// output zeigt auf output_capacity beschreibbare Bytes.
/// output_len zeigt auf einen beschreibbaren u32.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_data_read(
    base_dir: *const c_char,
    handle: *const u8,
    domain: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe { *output_len = 0 };
    }

    if base_dir.is_null() || handle.is_null() || output.is_null() || output_len.is_null() {
        return 0;
    }

    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };

    let Some(domain) = v3_data_domain_from_ffi(domain) else {
        return 0;
    };

    let mut session_handle = [0u8; 16];
    unsafe {
        std::ptr::copy_nonoverlapping(handle, session_handle.as_mut_ptr(), session_handle.len());
    }

    let result = vault_v3_session::with_active_session(&session_handle, || {
        vault_v3_data_store::read(Path::new(dir_str), domain)
    });

    session_handle.zeroize();

    match result {
        Ok(Ok(None)) => 2,
        Ok(Ok(Some(mut encrypted))) => {
            if encrypted.len() > MAX_V3_DATA_CIPHERTEXT_BYTES {
                encrypted.zeroize();
                return 0;
            }

            if encrypted.len() > output_capacity as usize {
                encrypted.zeroize();
                return -1;
            }

            if !encrypted.is_empty() {
                unsafe {
                    std::ptr::copy_nonoverlapping(encrypted.as_ptr(), output, encrypted.len());
                }
            }

            unsafe {
                *output_len = encrypted.len() as u32;
            }

            encrypted.zeroize();
            1
        }
        _ => 0,
    }
}

/// Speichert einen bereits verschlüsselten V3-Datensatz atomar.
///
/// domain: 1 = Contacts, 2 = Groups.
///
/// # Safety
/// base_dir muss ein gültiger nullterminierter C-String sein.
/// handle zeigt auf 16 lesbare Bytes.
/// encrypted zeigt auf encrypted_len lesbare Bytes.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_data_write(
    base_dir: *const c_char,
    handle: *const u8,
    domain: u32,
    encrypted: *const u8,
    encrypted_len: u32,
) -> i32 {
    if base_dir.is_null()
        || handle.is_null()
        || encrypted.is_null()
        || encrypted_len < 28
        || encrypted_len as usize > MAX_V3_DATA_CIPHERTEXT_BYTES
    {
        return 0;
    }

    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };

    let Some(domain) = v3_data_domain_from_ffi(domain) else {
        return 0;
    };

    let mut session_handle = [0u8; 16];
    unsafe {
        std::ptr::copy_nonoverlapping(handle, session_handle.as_mut_ptr(), session_handle.len());
    }

    let encrypted_data = unsafe { slice::from_raw_parts(encrypted, encrypted_len as usize) };

    let result = vault_v3_session::with_active_session(&session_handle, || {
        vault_v3_data_store::write(Path::new(dir_str), domain, encrypted_data)
    });

    session_handle.zeroize();

    match result {
        Ok(Ok(())) => 1,
        _ => 0,
    }
}

/// Löscht genau einen V3-Datensatz.
///
/// domain: 1 = Contacts, 2 = Groups.
///
/// # Safety
/// base_dir muss ein gültiger nullterminierter C-String sein.
/// handle zeigt auf 16 lesbare Bytes.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_data_delete(
    base_dir: *const c_char,
    handle: *const u8,
    domain: u32,
) -> i32 {
    if base_dir.is_null() || handle.is_null() {
        return 0;
    }

    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };

    let Some(domain) = v3_data_domain_from_ffi(domain) else {
        return 0;
    };

    let mut session_handle = [0u8; 16];
    unsafe {
        std::ptr::copy_nonoverlapping(handle, session_handle.as_mut_ptr(), session_handle.len());
    }

    let result = vault_v3_session::with_active_session(&session_handle, || {
        vault_v3_data_store::delete(Path::new(dir_str), domain)
    });

    session_handle.zeroize();

    match result {
        Ok(Ok(())) => 1,
        _ => 0,
    }
}

/// Entfernt die V3-Datensätze und exakt passende temporäre Dateien.
///
/// Diese Funktion benötigt absichtlich keinen Session-Handle.
/// Sie kann nur ausgeführt werden, wenn die Session-Registry leer ist.
/// Während des Wipes verhindert die Registry-Sperre neue Registrierungen.
///
/// # Safety
/// base_dir muss ein gültiger nullterminierter C-String sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_data_wipe(base_dir: *const c_char) -> i32 {
    if base_dir.is_null() {
        return 0;
    }

    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };

    let result =
        vault_v3_session::with_no_active_sessions(|| vault_v3_data_store::wipe(Path::new(dir_str)));

    match result {
        Ok(Ok(())) => 1,
        _ => 0,
    }
}

/// Invalidiert alle V3-Sessions und entfernt anschließend V3-Daten
/// sowie die Vault-Datei unter derselben exklusiven Registry-Sperre.
///
/// Die Registry wird zuerst geleert. Auch wenn die Datenbereinigung
/// fehlschlägt, wird das Entfernen der Vault-Datei noch versucht.
///
/// # Safety
/// base_dir muss ein gültiger nullterminierter C-String sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_v3_panic_wipe(base_dir: *const c_char) -> i32 {
    if base_dir.is_null() {
        return 0;
    }

    let Ok(dir_str) = (unsafe { CStr::from_ptr(base_dir) }).to_str() else {
        return 0;
    };

    let base = Path::new(dir_str);

    let result = vault_v3_session::invalidate_all_and(|| {
        let data_ok = vault_v3_data_store::wipe(base).is_ok();
        let vault_ok = vault_v3_store::VaultV3Store::new(base).remove().is_ok();

        data_ok && vault_ok
    });

    match result {
        Ok(true) => 1,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hybrid_keypair_produces_matching_session_keys() {
        let bob = crypto::HybridKeypair::generate();
        let bundle = bob.public_bundle();
        let (message, mut alice_key) = crypto::HybridKeypair::encapsulate_to(&bundle).unwrap();
        let mut bob_key = bob.decapsulate_from(&message).unwrap();

        assert_eq!(alice_key.0, bob_key.0);
        alice_key.0.zeroize();
        bob_key.0.zeroize();
    }

    #[test]
    fn hybrid_rejects_non_contributory_x25519_public_key() {
        let peer = crypto::HybridKeypair::generate();
        let mut bundle = peer.public_bundle();
        bundle.x25519_public = [0u8; 32];

        assert!(matches!(
            crypto::HybridKeypair::encapsulate_to(&bundle),
            Err(crypto::CryptoError::InvalidInput)
        ));
    }

    #[test]
    fn hybrid_rejects_non_contributory_ephemeral_key() {
        let peer = crypto::HybridKeypair::generate();
        let (mut message, _) =
            crypto::HybridKeypair::encapsulate_to(&peer.public_bundle()).unwrap();

        message.x25519_ephemeral_public = [0u8; 32];

        assert!(matches!(
            peer.decapsulate_from(&message),
            Err(crypto::CryptoError::InvalidInput)
        ));
    }

    #[test]
    fn ratchet_changes_key_and_zeroizes_source() {
        let mut first = crypto::SessionKey([7u8; 32]);
        let mut second = first.clone();
        crypto::rotate_key(&mut second).unwrap();

        assert_ne!(first.0, second.0);
        first.0.zeroize();
        second.0.zeroize();
    }

    #[test]
    fn invite_bound_session_key_binds_invite_channel_and_handshake() {
        let hybrid = crypto::SessionKey([1u8; 32]);
        let invite_secret = [2u8; 32];
        let handshake_id = [3u8; 16];
        let bound = crypto::derive_invite_bound_session_key(
            &hybrid,
            &invite_secret,
            "channel-a",
            &handshake_id,
        )
        .unwrap();
        let same = crypto::derive_invite_bound_session_key(
            &hybrid,
            &invite_secret,
            "channel-a",
            &handshake_id,
        )
        .unwrap();
        let other_invite = crypto::derive_invite_bound_session_key(
            &hybrid,
            &[4u8; 32],
            "channel-a",
            &handshake_id,
        )
        .unwrap();
        let other_channel = crypto::derive_invite_bound_session_key(
            &hybrid,
            &invite_secret,
            "channel-b",
            &handshake_id,
        )
        .unwrap();
        let other_handshake = crypto::derive_invite_bound_session_key(
            &hybrid,
            &invite_secret,
            "channel-a",
            &[5u8; 16],
        )
        .unwrap();

        assert_eq!(bound.0, same.0);
        assert_ne!(bound.0, other_invite.0);
        assert_ne!(bound.0, other_channel.0);
        assert_ne!(bound.0, other_handshake.0);
    }

    #[test]
    fn screensaver_password_uses_argon2_and_rejects_invalid_passwords() {
        use argon2::{
            password_hash::{PasswordHasher, SaltString},
            Argon2,
        };

        let password = "123456";
        let verifier = vault::hash_screensaver_password(password).unwrap();

        assert!(verifier.starts_with("$argon2"));
        assert!(vault::verify_screensaver_password(password, &verifier));
        assert!(!vault::verify_screensaver_password("654321", &verifier));
        assert!(vault::hash_screensaver_password("12345").is_err());
        assert!(vault::hash_screensaver_password("1234567890123").is_err());
        assert!(vault::hash_screensaver_password("12345a").is_err());
        assert!(vault::hash_screensaver_password("LettersOnlyPass").is_err());
        assert!(vault::hash_screensaver_password("Password123!").is_err());

        let legacy_password = "SecurePass1234";
        let legacy_salt = SaltString::generate(&mut rand_core::OsRng);
        let legacy_verifier = Argon2::default()
            .hash_password(legacy_password.as_bytes(), &legacy_salt)
            .unwrap()
            .to_string();
        assert!(vault::verify_screensaver_password(
            legacy_password,
            &legacy_verifier
        ));
    }

    #[test]
    fn screensaver_password_ffi_round_trips_verifier() {
        use std::ffi::CString;

        let password = CString::new("123456").unwrap();
        let wrong_password = CString::new("654321").unwrap();
        let mut output = [0u8; 512];
        let mut output_len = 0u32;

        assert_eq!(
            unsafe {
                shadowspeak_screensaver_password_hash(
                    password.as_ptr(),
                    output.as_mut_ptr(),
                    output.len() as u32,
                    &mut output_len,
                )
            },
            1
        );
        let verifier = CString::new(&output[..output_len as usize]).unwrap();
        assert_eq!(
            unsafe {
                shadowspeak_screensaver_password_verify(password.as_ptr(), verifier.as_ptr())
            },
            1
        );
        assert_eq!(
            unsafe {
                shadowspeak_screensaver_password_verify(wrong_password.as_ptr(), verifier.as_ptr())
            },
            0
        );

        let invalid_password = CString::new("12345").unwrap();
        assert_eq!(
            unsafe {
                shadowspeak_screensaver_password_hash(
                    invalid_password.as_ptr(),
                    output.as_mut_ptr(),
                    output.len() as u32,
                    &mut output_len,
                )
            },
            -1
        );
        assert_eq!(output_len, 0);
    }

    #[test]
    fn v3_ffi_full_lifecycle_preserves_vault_and_invalidates_sessions() {
        use std::ffi::CString;
        use std::fs;
        use std::time::{SystemTime, UNIX_EPOCH};

        let _ = shadowspeak_v3_sessions_invalidate_all();

        let unique = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();

        let base_dir = std::env::temp_dir().join(format!(
            "shadowspeak-v3-ffi-{}-{unique}",
            std::process::id()
        ));

        fs::create_dir_all(&base_dir).unwrap();

        let dir = CString::new(base_dir.to_str().unwrap()).unwrap();
        let real_pin = CString::new("real-1234").unwrap();
        let decoy_pin = CString::new("decoy-9876").unwrap();
        let wrong_pin = CString::new("wrong-0000").unwrap();

        let payload = b"V3 FFI lifecycle integration payload";

        let init = unsafe {
            shadowspeak_v3_vault_init(
                dir.as_ptr(),
                real_pin.as_ptr(),
                decoy_pin.as_ptr(),
                payload.as_ptr(),
                payload.len() as u32,
            )
        };
        assert_eq!(init, 1, "V3 init muss erfolgreich sein");

        let vault_path = base_dir.join("shadow_vault.v3");
        assert!(vault_path.is_file());

        let original_blob = fs::read(&vault_path).unwrap();

        // Ein zweiter Init-Aufruf darf den bestehenden Vault nicht ersetzen.
        let second_init = unsafe {
            shadowspeak_v3_vault_init(
                dir.as_ptr(),
                real_pin.as_ptr(),
                decoy_pin.as_ptr(),
                b"replacement".as_ptr(),
                b"replacement".len() as u32,
            )
        };
        assert_eq!(second_init, 2);
        assert_eq!(fs::read(&vault_path).unwrap(), original_blob);

        // Decoy-PIN: kein Session-Handle und keine Dateiveränderung.
        let mut decoy_handle = [0xAAu8; 16];
        let decoy_result = unsafe {
            shadowspeak_v3_vault_unlock(
                dir.as_ptr(),
                decoy_pin.as_ptr(),
                decoy_handle.as_mut_ptr(),
                decoy_handle.len() as u32,
            )
        };

        assert_eq!(decoy_result, 2);
        assert_eq!(decoy_handle, [0u8; 16]);
        assert_eq!(fs::read(&vault_path).unwrap(), original_blob);

        // Falscher PIN darf keine Session erzeugen.
        let mut wrong_handle = [0xAAu8; 16];
        let wrong_result = unsafe {
            shadowspeak_v3_vault_unlock(
                dir.as_ptr(),
                wrong_pin.as_ptr(),
                wrong_handle.as_mut_ptr(),
                wrong_handle.len() as u32,
            )
        };

        assert_eq!(wrong_result, 0);
        assert_eq!(wrong_handle, [0u8; 16]);

        // Real-PIN muss weiterhin funktionieren.
        let mut handle = [0u8; 16];
        let unlock_result = unsafe {
            shadowspeak_v3_vault_unlock(
                dir.as_ptr(),
                real_pin.as_ptr(),
                handle.as_mut_ptr(),
                handle.len() as u32,
            )
        };

        assert_eq!(unlock_result, 1);
        assert_ne!(handle, [0u8; 16]);

        // Payload über die FFI lesen.
        let mut read_buffer = [0u8; 128];
        let mut read_len = 0u32;

        let read_result = unsafe {
            shadowspeak_v3_session_read_payload(
                handle.as_ptr(),
                read_buffer.as_mut_ptr(),
                read_buffer.len() as u32,
                &mut read_len,
            )
        };

        assert_eq!(read_result, 1);
        assert_eq!(&read_buffer[..read_len as usize], payload);

        // Contacts-Daten verschlüsseln und wieder entschlüsseln.
        let plaintext = b"encrypted contacts data";
        let mut encrypted = [0u8; 128];
        let mut encrypted_len = 0u32;

        let encrypt_result = unsafe {
            shadowspeak_v3_session_encrypt(
                handle.as_ptr(),
                1,
                plaintext.as_ptr(),
                plaintext.len() as u32,
                encrypted.as_mut_ptr(),
                encrypted.len() as u32,
                &mut encrypted_len,
            )
        };

        assert_eq!(encrypt_result, 1);
        assert!(encrypted_len > plaintext.len() as u32);

        let mut decrypted = [0u8; 128];
        let mut decrypted_len = 0u32;

        let decrypt_result = unsafe {
            shadowspeak_v3_session_decrypt(
                handle.as_ptr(),
                1,
                encrypted.as_ptr(),
                encrypted_len,
                decrypted.as_mut_ptr(),
                decrypted.len() as u32,
                &mut decrypted_len,
            )
        };

        assert_eq!(decrypt_result, 1);
        assert_eq!(&decrypted[..decrypted_len as usize], plaintext);

        // Der Groups-Domain darf nicht mit Contacts-Daten entschlüsseln.
        let wrong_domain_result = unsafe {
            shadowspeak_v3_session_decrypt(
                handle.as_ptr(),
                2,
                encrypted.as_ptr(),
                encrypted_len,
                decrypted.as_mut_ptr(),
                decrypted.len() as u32,
                &mut decrypted_len,
            )
        };

        assert_eq!(wrong_domain_result, 0);

        // Einzelne Session schließen.
        assert_eq!(unsafe { shadowspeak_v3_session_close(handle.as_ptr()) }, 1);

        assert_eq!(
            unsafe {
                shadowspeak_v3_session_read_payload(
                    handle.as_ptr(),
                    read_buffer.as_mut_ptr(),
                    read_buffer.len() as u32,
                    &mut read_len,
                )
            },
            0
        );

        // Neue Session öffnen und global invalidieren.
        let mut second_handle = [0u8; 16];

        assert_eq!(
            unsafe {
                shadowspeak_v3_vault_unlock(
                    dir.as_ptr(),
                    real_pin.as_ptr(),
                    second_handle.as_mut_ptr(),
                    second_handle.len() as u32,
                )
            },
            1
        );

        assert_eq!(shadowspeak_v3_sessions_invalidate_all(), 1);

        assert_eq!(
            unsafe {
                shadowspeak_v3_session_read_payload(
                    second_handle.as_ptr(),
                    read_buffer.as_mut_ptr(),
                    read_buffer.len() as u32,
                    &mut read_len,
                )
            },
            0
        );

        // Decoy und Session-Invalidierung dürfen den Vault nicht löschen.
        assert!(vault_path.is_file());
        assert_eq!(fs::read(&vault_path).unwrap(), original_blob);

        fs::remove_dir_all(&base_dir).unwrap();
    }

    #[test]
    fn v3_ffi_panic_wipe_reports_failure_and_invalidates_sessions() {
        use std::ffi::CString;
        use std::fs;
        use std::os::unix::fs::symlink;
        use std::time::{SystemTime, UNIX_EPOCH};

        let _ = shadowspeak_v3_sessions_invalidate_all();

        let unique = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();

        let base_dir = std::env::temp_dir().join(format!(
            "shadowspeak-v3-panic-ffi-{}-{unique}",
            std::process::id()
        ));
        let outside_dir = std::env::temp_dir().join(format!(
            "shadowspeak-v3-panic-outside-{}-{unique}",
            std::process::id()
        ));

        fs::create_dir_all(&base_dir).unwrap();
        fs::create_dir_all(&outside_dir).unwrap();

        let outside_file = outside_dir.join("must-survive.txt");
        fs::write(&outside_file, b"outside-data-must-survive").unwrap();

        let dir = CString::new(base_dir.to_str().unwrap()).unwrap();
        let real_pin = CString::new("real-1234").unwrap();
        let payload = b"Panic wipe failure-path payload";

        assert_eq!(
            unsafe {
                shadowspeak_v3_vault_init(
                    dir.as_ptr(),
                    real_pin.as_ptr(),
                    CString::new("decoy-9876").unwrap().as_ptr(),
                    payload.as_ptr(),
                    payload.len() as u32,
                )
            },
            1
        );

        let vault_path = base_dir.join("shadow_vault.v3");
        assert!(vault_path.is_file());

        let mut handle = [0u8; 16];
        assert_eq!(
            unsafe {
                shadowspeak_v3_vault_unlock(
                    dir.as_ptr(),
                    real_pin.as_ptr(),
                    handle.as_mut_ptr(),
                    handle.len() as u32,
                )
            },
            1
        );
        assert_ne!(handle, [0u8; 16]);

        // Ein Symlink als v3_data-Verzeichnis muss die Datenbereinigung
        // fail-closed abbrechen, ohne das externe Ziel anzutasten.
        symlink(&outside_dir, base_dir.join("v3_data")).unwrap();

        let wipe_result = unsafe { shadowspeak_v3_panic_wipe(dir.as_ptr()) };
        assert_eq!(
            wipe_result, 0,
            "Fehlerhafte Datenbereinigung muss 0 liefern"
        );

        // Auch bei fehlgeschlagener Datenbereinigung muss die Session
        // invalidiert worden sein.
        let mut read_buffer = [0u8; 128];
        let mut read_len = 0u32;
        assert_eq!(
            unsafe {
                shadowspeak_v3_session_read_payload(
                    handle.as_ptr(),
                    read_buffer.as_mut_ptr(),
                    read_buffer.len() as u32,
                    &mut read_len,
                )
            },
            0,
            "Panic-Wipe muss die Session auch bei Fehler invalidieren"
        );

        // Die Vault-Datei wird unabhängig vom Fehler der Datenbereinigung
        // weiterhin entfernt.
        assert!(
            !vault_path.exists(),
            "Vault-Datei muss trotz fehlgeschlagener Datenbereinigung entfernt werden"
        );

        // Weder der externe Ordner noch seine Inhalte dürfen verändert werden.
        assert_eq!(
            fs::read(&outside_file).unwrap(),
            b"outside-data-must-survive"
        );
        assert!(fs::symlink_metadata(base_dir.join("v3_data"))
            .unwrap()
            .file_type()
            .is_symlink());

        fs::remove_dir_all(&base_dir).unwrap();
        fs::remove_dir_all(&outside_dir).unwrap();
    }
}

#[cfg(test)]
#[path = "tests.rs"]
mod integration_tests;
pub mod kdf;

/// Verschlüsselt Kontaktdaten mit einem Argon2id-abgeleiteten Schlüssel.
///
/// Im Gegensatz zu `shadowspeak_relay_encrypt` wird hier nicht HKDF auf
/// Join-Secret + Kanal-ID verwendet, sondern Argon2id auf PIN + Vault-Salt.
/// Der Vault-Salt wird als 16-Byte-Parameter übergeben.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_contacts_encrypt(
    pin: *const c_char,
    vault_salt: *const u8,
    vault_salt_len: u32,
    aad: *const c_char,
    plaintext: *const u8,
    plaintext_len: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe {
            *output_len = 0;
        }
    }
    if plaintext_len == 0 || plaintext_len > MAX_FFI_PAYLOAD_BYTES {
        return 0;
    }
    if pin.is_null()
        || vault_salt.is_null()
        || aad.is_null()
        || plaintext.is_null()
        || output.is_null()
        || output_len.is_null()
    {
        return 0;
    }
    if vault_salt_len != 16 {
        return 0;
    }
    let Ok(pin_str) = unsafe { CStr::from_ptr(pin) }.to_str() else {
        return 0;
    };
    let Ok(aad_str) = unsafe { CStr::from_ptr(aad) }.to_str() else {
        return 0;
    };
    let salt: [u8; 16] = unsafe {
        std::slice::from_raw_parts(vault_salt, 16)
            .try_into()
            .unwrap()
    };
    let Ok(key) = crypto::derive_contacts_session_key(pin_str, &salt) else {
        return 0;
    };
    let plaintext_slice = unsafe { std::slice::from_raw_parts(plaintext, plaintext_len as usize) };
    let Ok(ciphertext) = crypto::encrypt_aead(&key, aad_str.as_bytes(), plaintext_slice) else {
        return 0;
    };
    if ciphertext.len() > output_capacity as usize {
        return 0;
    }
    unsafe {
        std::ptr::copy_nonoverlapping(ciphertext.as_ptr(), output, ciphertext.len());
        *output_len = ciphertext.len() as u32;
    }
    1
}

/// Liest den 16-Byte-Salt des Real-Slots aus `shadow_vault.v2`.
///
/// Der Salt wird für die Argon2id-Ableitung des Kontakt-Schlüssels benötigt.
/// Gibt 1 bei Erfolg zurück und schreibt 16 Bytes in `output`.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_vault_get_salt(
    base_dir: *const c_char,
    output: *mut u8,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe {
            *output_len = 0;
        }
    }
    if base_dir.is_null() || output.is_null() || output_len.is_null() {
        return 0;
    }
    let Ok(dir_str) = unsafe { CStr::from_ptr(base_dir) }.to_str() else {
        return 0;
    };
    let dir = std::path::Path::new(dir_str);
    let v2_path = dir.join("shadow_vault.v2");
    let Ok(blob) = std::fs::read(&v2_path) else {
        return 0;
    };
    if blob.len() < 8 + 2 * 16 || !blob.starts_with(b"SHDWV002") {
        return 0;
    }
    // Slot 0 (Real-Slot) beginnt bei Offset 8, Salt ist die ersten 16 Bytes.
    let salt = &blob[8..24];
    unsafe {
        std::ptr::copy_nonoverlapping(salt.as_ptr(), output, 16);
        *output_len = 16;
    }
    1
}

/// Entschlüsselt Kontaktdaten mit einem Argon2id-abgeleiteten Schlüssel.
///
/// Gegenstück zu `shadowspeak_contacts_encrypt`.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_contacts_decrypt(
    pin: *const c_char,
    vault_salt: *const u8,
    vault_salt_len: u32,
    aad: *const c_char,
    ciphertext: *const u8,
    ciphertext_len: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe {
            *output_len = 0;
        }
    }
    if ciphertext_len == 0 || ciphertext_len > MAX_FFI_PAYLOAD_BYTES + 28 {
        return 0;
    }
    if pin.is_null()
        || vault_salt.is_null()
        || aad.is_null()
        || ciphertext.is_null()
        || output.is_null()
        || output_len.is_null()
    {
        return 0;
    }
    if vault_salt_len != 16 {
        return 0;
    }
    let Ok(pin_str) = unsafe { CStr::from_ptr(pin) }.to_str() else {
        return 0;
    };
    let Ok(aad_str) = unsafe { CStr::from_ptr(aad) }.to_str() else {
        return 0;
    };
    let salt: [u8; 16] = unsafe {
        std::slice::from_raw_parts(vault_salt, 16)
            .try_into()
            .unwrap()
    };
    let Ok(key) = crypto::derive_contacts_session_key(pin_str, &salt) else {
        return 0;
    };
    let ciphertext_slice =
        unsafe { std::slice::from_raw_parts(ciphertext, ciphertext_len as usize) };
    let Ok(plaintext) =
        crypto::decrypt_aead(&key, aad_str.as_bytes(), ciphertext_slice).map(Zeroizing::new)
    else {
        return 0;
    };
    if plaintext.len() > output_capacity as usize {
        return 0;
    }
    unsafe {
        std::ptr::copy_nonoverlapping(plaintext.as_ptr(), output, plaintext.len());
        *output_len = plaintext.len() as u32;
    }
    1
}

// ============================================================
// Update-Signaturprüfung (Schritt 1 – EncroChat-Lücke)
// ============================================================

use serde::{Deserialize, Serialize};
use std::time::{SystemTime, UNIX_EPOCH};

/// Fest eingebetteter öffentlicher Update-Signaturschlüssel (Ed25519).
/// Wird zur Kompilierungszeit festgeschrieben und niemals vom Relay abgerufen.
/// TODO: Durch den tatsächlichen öffentlichen Schlüssel des Release-Signierschlüssels ersetzen.
const UPDATE_PUBLIC_KEY_BYTES: [u8; 32] = [
    101, 201, 251, 68, 239, 117, 184, 5, 207, 37, 35, 97, 77, 147, 149, 141, 159, 48, 172, 30, 17,
    21, 94, 159, 90, 172, 182, 170, 151, 5, 28, 2,
];

#[derive(Debug, Deserialize, Serialize)]
pub struct UpdateManifest {
    pub version: u64,
    pub expires_at: u64,
    pub package_sha256: String,
}

#[derive(Debug)]
pub enum UpdateVerifyError {
    InvalidSignature,
    VersionNotHigher { current: u64, offered: u64 },
    ManifestExpired { expires_at: u64, now: u64 },
    PackageHashMismatch,
    ManifestParseError(String),
}

pub fn verify_update_package(
    package_bytes: &[u8],
    signature_bytes: &[u8],
    manifest_json: &str,
    current_max_version: u64,
) -> Result<u64, UpdateVerifyError> {
    let manifest: UpdateManifest = serde_json::from_str(manifest_json)
        .map_err(|e| UpdateVerifyError::ManifestParseError(e.to_string()))?;

    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|e| UpdateVerifyError::ManifestParseError(e.to_string()))?
        .as_secs();
    if manifest.expires_at <= now {
        return Err(UpdateVerifyError::ManifestExpired {
            expires_at: manifest.expires_at,
            now,
        });
    }

    if manifest.version <= current_max_version {
        return Err(UpdateVerifyError::VersionNotHigher {
            current: current_max_version,
            offered: manifest.version,
        });
    }

    use sha2::{Digest, Sha256};
    let computed = Sha256::digest(package_bytes);
    let computed_hex = hex::encode(computed);
    if computed_hex != manifest.package_sha256 {
        return Err(UpdateVerifyError::PackageHashMismatch);
    }

    let verifying_key = VerifyingKey::from_bytes(&UPDATE_PUBLIC_KEY_BYTES)
        .map_err(|_| UpdateVerifyError::InvalidSignature)?;
    let signature =
        Signature::from_slice(signature_bytes).map_err(|_| UpdateVerifyError::InvalidSignature)?;
    verifying_key
        .verify(package_bytes, &signature)
        .map_err(|_| UpdateVerifyError::InvalidSignature)?;

    Ok(manifest.version)
}

/// FFI-Export für Dart: 0 bei Erfolg, sonst Fehlercode.
#[no_mangle]
pub extern "C" fn shadowspeak_verify_update_package(
    package_ptr: *const u8,
    package_len: usize,
    signature_ptr: *const u8,
    signature_len: usize,
    manifest_json_ptr: *const u8,
    manifest_json_len: usize,
    current_max_version: u64,
    out_new_version: *mut u64,
) -> i32 {
    let package = unsafe { std::slice::from_raw_parts(package_ptr, package_len) };
    let signature = unsafe { std::slice::from_raw_parts(signature_ptr, signature_len) };
    let manifest_bytes =
        unsafe { std::slice::from_raw_parts(manifest_json_ptr, manifest_json_len) };
    let manifest_json = match std::str::from_utf8(manifest_bytes) {
        Ok(s) => s,
        Err(_) => return -5,
    };

    match verify_update_package(package, signature, manifest_json, current_max_version) {
        Ok(new_version) => {
            unsafe {
                *out_new_version = new_version;
            }
            0
        }
        Err(UpdateVerifyError::InvalidSignature) => -1,
        Err(UpdateVerifyError::VersionNotHigher { .. }) => -2,
        Err(UpdateVerifyError::ManifestExpired { .. }) => -3,
        Err(UpdateVerifyError::PackageHashMismatch) => -4,
        Err(UpdateVerifyError::ManifestParseError(_)) => -5,
    }
}

#[no_mangle]
pub extern "C" fn shadowspeak_get_max_installed_version() -> u64 {
    // TODO: VaultV3Store lesen und max_installed_version zurückgeben
    0
}

#[no_mangle]
pub extern "C" fn shadowspeak_set_max_installed_version(_version: u64) -> i32 {
    // TODO: VaultV3Store schreiben
    0
}
