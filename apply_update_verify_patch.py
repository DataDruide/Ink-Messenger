#!/usr/bin/env python3
"""
ShadowSpeak – Schritt 1: Update-Signaturprüfung
Fügt Update-Verify-Code in Rust-Core, Vault-Store und Dart-Bridge ein.
Idempotent, mit Backups. Ausführen im Repository-Root (~/shadowspeak).
"""

import os
import sys
import shutil
import re
from datetime import datetime
from pathlib import Path

REPO_ROOT = Path.cwd()
TIMESTAMP = datetime.now().strftime("%Y%m%d-%H%M%S")
BACKUP_DIR = REPO_ROOT / ".patch-backups" / f"update-verify-{TIMESTAMP}"

def backup_file(rel_path: str):
    src = REPO_ROOT / rel_path
    if not src.exists():
        print(f"  [WARN] Datei nicht gefunden, wird übersprungen: {rel_path}")
        return None
    dst = BACKUP_DIR / rel_path
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)
    return src

def read_file(rel_path: str) -> str:
    return (REPO_ROOT / rel_path).read_text(encoding="utf-8")

def write_file(rel_path: str, content: str) -> None:
    (REPO_ROOT / rel_path).write_text(content, encoding="utf-8")

def ensure_trailing_newline(s: str) -> str:
    return s if s.endswith("\n") else s + "\n"

def patch_cargo_toml():
    rel = "crates/shadowspeak-core/Cargo.toml"
    backup_file(rel)
    content = read_file(rel)
    deps = {
        "ed25519-dalek": 'ed25519-dalek = { version = "2", features = ["verify"] }',
        "sha2": 'sha2 = "0.10"',
        "hex": 'hex = "0.4"',
        "serde_json": 'serde_json = "1"',
    }
    m = re.search(r'^\[dependencies\]\s*$', content, re.MULTILINE)
    if not m:
        print("  [WARN] [dependencies] nicht gefunden – Cargo.toml wird manuell geprüft.")
        return
    insert_pos = m.end()
    additions = []
    for pkg, line in deps.items():
        if re.search(rf'^{re.escape(pkg)}\s*=', content, re.MULTILINE):
            print(f"  [OK] {pkg} bereits in Cargo.toml vorhanden")
            continue
        additions.append(line)
    if additions:
        content = content[:insert_pos] + "\n" + "\n".join(additions) + "\n" + content[insert_pos:]
        write_file(rel, ensure_trailing_newline(content))
        print(f"  [OK] Cargo.toml: {len(additions)} Abhängigkeit(en) ergänzt")
    else:
        print("  [OK] Cargo.toml: keine Änderungen nötig")

UPDATE_VERIFY_MODULE = r'''
// ============================================================
// Update-Signaturprüfung (Schritt 1 – EncroChat-Lücke)
// ============================================================

use ed25519_dalek::{Signature, Verifier, VerifyingKey};
use serde::{Deserialize, Serialize};
use std::time::{SystemTime, UNIX_EPOCH};

/// Fest eingebetteter öffentlicher Update-Signaturschlüssel (Ed25519).
/// Wird zur Kompilierungszeit festgeschrieben und niemals vom Relay abgerufen.
/// TODO: Durch den tatsächlichen öffentlichen Schlüssel des Release-Signierschlüssels ersetzen.
const UPDATE_PUBLIC_KEY_BYTES: [u8; 32] = [
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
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
    let signature = Signature::from_slice(signature_bytes)
        .map_err(|_| UpdateVerifyError::InvalidSignature)?;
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
    let manifest_bytes = unsafe { std::slice::from_raw_parts(manifest_json_ptr, manifest_json_len) };
    let manifest_json = match std::str::from_utf8(manifest_bytes) {
        Ok(s) => s,
        Err(_) => return -5,
    };

    match verify_update_package(package, signature, manifest_json, current_max_version) {
        Ok(new_version) => {
            unsafe { *out_new_version = new_version; }
            0
        }
        Err(UpdateVerifyError::InvalidSignature) => -1,
        Err(UpdateVerifyError::VersionNotHigher { .. }) => -2,
        Err(UpdateVerifyError::ManifestExpired { .. }) => -3,
        Err(UpdateVerifyError::PackageHashMismatch) => -4,
        Err(UpdateVerifyError::ManifestParseError(_)) => -5,
    }
}
'''

def patch_lib_rs():
    rel = "crates/shadowspeak-core/src/lib.rs"
    backup_file(rel)
    content = read_file(rel)
    if "shadowspeak_verify_update_package" in content:
        print("  [OK] lib.rs: Update-Verify-Code bereits vorhanden")
        return
    if "use ed25519_dalek::" in content:
        print("  [WARN] lib.rs: ed25519_dalek bereits importiert – bitte Import manuell prüfen")
    content = ensure_trailing_newline(content) + UPDATE_VERIFY_MODULE + "\n"
    write_file(rel, content)
    print("  [OK] lib.rs: Update-Verify-Modul angehängt")

def patch_vault_v3_store():
    rel = "crates/shadowspeak-core/src/vault_v3_store.rs"
    backup_file(rel)
    content = read_file(rel)
    if "max_installed_version" in content:
        print("  [OK] vault_v3_store.rs: max_installed_version bereits vorhanden")
        return
    m = re.search(r'pub struct (\w*Metadata\w*)\s*\{', content)
    if not m:
        print("  [WARN] vault_v3_store.rs: Keine Metadata-Struktur gefunden – bitte manuell ergänzen")
        return
    struct_name = m.group(1)
    brace_start = content.find("{", m.start())
    brace_end = content.find("}", brace_start)
    if brace_end == -1:
        print("  [WARN] vault_v3_store.rs: Struktur-Klammer nicht gefunden")
        return
    insert = "\n    /// Höchste bereits installierte Update-Version (Anti-Rollback).\n    #[serde(default)]\n    pub max_installed_version: u64,\n"
    content = content[:brace_end] + insert + content[brace_end:]
    getter_setter = r'''
// ------------------------------------------------------------
// Update-Version (Anti-Rollback) – Schritt 1
// ------------------------------------------------------------

impl VaultV3Store {
    pub fn get_max_installed_version(&self) -> u64 {
        self.metadata.max_installed_version
    }

    pub fn set_max_installed_version(&mut self, version: u64) -> Result<(), VaultError> {
        if version <= self.metadata.max_installed_version {
            return Err(VaultError::VersionNotHigher);
        }
        self.metadata.max_installed_version = version;
        self.persist_metadata()
    }
}
'''
    if "get_max_installed_version" not in content:
        content = ensure_trailing_newline(content) + getter_setter
    write_file(rel, content)
    print(f"  [OK] vault_v3_store.rs: max_installed_version in {struct_name} ergänzt")

DART_METHOD = r'''
  /// Prüft ein Update-Paket gegen den im Rust-Core eingebetteten öffentlichen Schlüssel.
  Future<int> verifyUpdatePackage({
    required Uint8List packageBytes,
    required Uint8List signatureBytes,
    required String manifestJson,
  }) async {
    final currentMax = await getMaxInstalledVersion();
    final packagePtr = malloc<Uint8>(packageBytes.length);
    final signaturePtr = malloc<Uint8>(signatureBytes.length);
    final manifestPtr = malloc<Uint8>(manifestJson.length);
    final outVersionPtr = malloc<Uint64>();
    try {
      packagePtr.asTypedList(packageBytes.length).setAll(0, packageBytes);
      signaturePtr.asTypedList(signatureBytes.length).setAll(0, signatureBytes);
      manifestPtr.asTypedList(manifestJson.length).setAll(0, manifestJson.codeUnits);
      final result = _native.shadowspeak_verify_update_package(
        packagePtr, packageBytes.length,
        signaturePtr, signatureBytes.length,
        manifestPtr, manifestJson.length,
        currentMax, outVersionPtr,
      );
      if (result != 0) {
        throw UpdateVerifyException(_mapErrorCode(result));
      }
      final newVersion = outVersionPtr.value;
      await _setMaxInstalledVersion(newVersion);
      return newVersion;
    } finally {
      malloc.free(packagePtr);
      malloc.free(signaturePtr);
      malloc.free(manifestPtr);
      malloc.free(outVersionPtr);
    }
  }

  Future<int> getMaxInstalledVersion() async {
    return await _native.shadowspeak_get_max_installed_version();
  }

  Future<void> _setMaxInstalledVersion(int version) async {
    await _native.shadowspeak_set_max_installed_version(version);
  }

  String _mapErrorCode(int code) {
    switch (code) {
      case -1: return 'Ungültige Update-Signatur';
      case -2: return 'Update-Version nicht höher als installierte Version';
      case -3: return 'Update-Manifest abgelaufen';
      case -4: return 'Paket-Hash stimmt nicht mit Manifest überein';
      case -5: return 'Manifest konnte nicht geparst werden';
      default: return 'Unbekannter Update-Prüffehler ($code)';
    }
  }
'''

def patch_vault_bridge():
    rel = "app/lib/services/vault_bridge.dart"
    backup_file(rel)
    content = read_file(rel)
    if "verifyUpdatePackage" in content:
        print("  [OK] vault_bridge.dart: verifyUpdatePackage bereits vorhanden")
        return
    m = re.search(r'class VaultBridge\s*\{', content)
    if not m:
        print("  [WARN] vault_bridge.dart: class VaultBridge nicht gefunden – bitte manuell ergänzen")
        return
    brace_start = content.find("{", m.start())
    depth = 0
    brace_end = -1
    for i in range(brace_start, len(content)):
        if content[i] == "{":
            depth += 1
        elif content[i] == "}":
            depth -= 1
            if depth == 0:
                brace_end = i
                break
    if brace_end == -1:
        print("  [WARN] vault_bridge.dart: Klassen-Klammer nicht gefunden")
        return
    content = content[:brace_end] + DART_METHOD + content[brace_end:]
    exc = r'''
class UpdateVerifyException implements Exception {
  final String message;
  UpdateVerifyException(this.message);
  @override
  String toString() => 'UpdateVerifyException: $message';
}
'''
    if "class UpdateVerifyException" not in content:
        content = ensure_trailing_newline(content) + exc
    write_file(rel, content)
    print("  [OK] vault_bridge.dart: verifyUpdatePackage + UpdateVerifyException ergänzt")

def check_ffi_bindings():
    print("  [HINWEIS] FFI-Bindungen müssen manuell ergänzt werden:")
    print("    In der Datei, die _native definiert (z. B. ffi_bindings.dart):")
    print("    - shadowspeak_verify_update_package")
    print("    - shadowspeak_get_max_installed_version")
    print("    - shadowspeak_set_max_installed_version")

def main():
    if not (REPO_ROOT / "crates/shadowspeak-core").exists():
        print("FEHLER: Bitte im Repository-Root (~/shadowspeak) ausführen.")
        sys.exit(1)
    print(f"Backup-Verzeichnis: {BACKUP_DIR}")
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    print("\n[1/5] Cargo.toml")
    patch_cargo_toml()
    print("\n[2/5] lib.rs")
    patch_lib_rs()
    print("\n[3/5] vault_v3_store.rs")
    patch_vault_v3_store()
    print("\n[4/5] vault_bridge.dart")
    patch_vault_bridge()
    print("\n[5/5] FFI-Bindungen")
    check_ffi_bindings()
    print("\n=== Fertig ===")
    print("Nächste Schritte:")
    print("  1. UPDATE_PUBLIC_KEY_BYTES in lib.rs durch echten Schlüssel ersetzen")
    print("  2. FFI-Bindungen in Dart ergänzen (siehe Hinweis oben)")
    print("  3. cargo fmt --all && cargo test --workspace --locked")
    print("  4. flutter analyze --no-pub && flutter test --no-pub --concurrency=1")

if __name__ == "__main__":
    main()
