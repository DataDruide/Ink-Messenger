pub mod crypto;
pub mod vault;

use std::ffi::CStr;
use std::os::raw::c_char;
use std::path::Path;
use vault::{SecureVault, UnlockOutcome};

#[no_mangle]
pub extern "C" fn shadowspeak_vault_init(
    base_dir: *const c_char,
    real_pin: *const c_char,
    fake_pin: *const c_char,
) -> i32 {
    if base_dir.is_null() || real_pin.is_null() || fake_pin.is_null() {
        return 0;
    }
    let dir_str = unsafe { CStr::from_ptr(base_dir) }.to_str().unwrap_or("");
    let real_str = unsafe { CStr::from_ptr(real_pin) }.to_str().unwrap_or("");
    let fake_str = unsafe { CStr::from_ptr(fake_pin) }.to_str().unwrap_or("");

    let vault = SecureVault::new(Path::new(dir_str));
    match vault.init(real_str, fake_str, b"shadowspeak-v0.1-init") {
        Ok(()) => 1,
        Err(_) => 0,
    }
}

#[no_mangle]
pub extern "C" fn shadowspeak_vault_unlock(
    base_dir: *const c_char,
    pin: *const c_char,
) -> i32 {
    if base_dir.is_null() || pin.is_null() {
        return 0;
    }
    let dir_str = unsafe { CStr::from_ptr(base_dir) }.to_str().unwrap_or("");
    let pin_str = unsafe { CStr::from_ptr(pin) }.to_str().unwrap_or("");

    let vault = SecureVault::new(Path::new(dir_str));
    match vault.unlock(pin_str) {
        Ok(UnlockOutcome::UnlockedReal(_)) => 1,
        Ok(UnlockOutcome::DecoyTriggered) => 2,
        _ => 0,
    }
}

#[no_mangle]
pub extern "C" fn shadowspeak_vault_exists(base_dir: *const c_char) -> i32 {
    if base_dir.is_null() {
        return 0;
    }
    let dir_str = unsafe { CStr::from_ptr(base_dir) }.to_str().unwrap_or("");
    let vault = SecureVault::new(Path::new(dir_str));
    if vault.exists() { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn shadowspeak_vault_enforce_inactivity(
    base_dir: *const c_char,
    last_activity_unix_secs: u64,
    now_unix_secs: u64,
) -> i32 {
    if base_dir.is_null() {
        return 0;
    }
    let dir_str = unsafe { CStr::from_ptr(base_dir) }.to_str().unwrap_or("");
    let vault = SecureVault::new(Path::new(dir_str));
    match vault.enforce_inactivity_kill(last_activity_unix_secs, now_unix_secs) {
        Ok(shredded) => if shredded { 1 } else { 0 },
        Err(_) => 0,
    }
}
