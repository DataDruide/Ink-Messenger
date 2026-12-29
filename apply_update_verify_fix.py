#!/usr/bin/env python3
"""
ShadowSpeak – Nachpatch für Schritt 1 (Update-Signaturprüfung)
Verwendet die tatsächlichen Strukturnamen aus der Diagnose.
"""

import sys
import shutil
import re
from datetime import datetime
from pathlib import Path

REPO_ROOT = Path.cwd()
TIMESTAMP = datetime.now().strftime("%Y%m%d-%H%M%S")
BACKUP_DIR = REPO_ROOT / ".patch-backups" / f"update-verify-fix-{TIMESTAMP}"

def backup_file(rel_path: str):
    src = REPO_ROOT / rel_path
    if not src.exists():
        print(f"  [WARN] Datei nicht gefunden: {rel_path}")
        return None
    dst = BACKUP_DIR / rel_path
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)
    return src

def read_file(rel_path: str) -> str:
    return (REPO_ROOT / rel_path).read_text(encoding="utf-8")

def write_file(rel_path: str, content: str) -> None:
    (REPO_ROOT / rel_path).write_text(content, encoding="utf-8")

def ensure_newline(s: str) -> str:
    return s if s.endswith("\n") else s + "\n"

# ---------------------------------------------------------------
# 1. vault_v3_store.rs: Feld in VaultV3Store ergänzen
# ---------------------------------------------------------------

def patch_vault_v3_store():
    rel = "crates/shadowspeak-core/src/vault_v3_store.rs"
    backup_file(rel)
    content = read_file(rel)

    if "max_installed_version" in content:
        print("  [OK] vault_v3_store.rs: max_installed_version bereits vorhanden")
        return

    # Finde die Struktur VaultV3Store
    m = re.search(r'pub struct VaultV3Store\s*\{', content)
    if not m:
        print("  [FEHLER] VaultV3Store nicht gefunden")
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
        print("  [FEHLER] Schließende Klammer von VaultV3Store nicht gefunden")
        return

    insert = "\n    /// Höchste bereits installierte Update-Version (Anti-Rollback).\n    #[serde(default)]\n    pub max_installed_version: u64,\n"
    content = content[:brace_end] + insert + content[brace_end:]

    getter_setter = r'''
// ------------------------------------------------------------
// Update-Version (Anti-Rollback) – Schritt 1
// ------------------------------------------------------------

impl VaultV3Store {
    pub fn get_max_installed_version(&self) -> u64 {
        self.max_installed_version
    }

    pub fn set_max_installed_version(&mut self, version: u64) -> Result<(), VaultError> {
        if version <= self.max_installed_version {
            return Err(VaultError::VersionNotHigher);
        }
        self.max_installed_version = version;
        Ok(())
    }
}
'''
    if "get_max_installed_version" not in content:
        content = ensure_newline(content) + getter_setter

    write_file(rel, content)
    print("  [OK] vault_v3_store.rs: max_installed_version + Getter/Setter ergänzt")

# ---------------------------------------------------------------
# 2. vault_bridge.dart: Methode in class VaultBridge ergänzen
# ---------------------------------------------------------------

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
      final result = _verifyUpdateNative(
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
    // TODO: An bestehende FFI-Bindung anbinden
    return 0;
  }

  Future<void> _setMaxInstalledVersion(int version) async {
    // TODO: An bestehende FFI-Bindung anbinden
  }

  int _verifyUpdateNative(
    Pointer<Uint8> packagePtr, int packageLen,
    Pointer<Uint8> signaturePtr, int signatureLen,
    Pointer<Uint8> manifestPtr, int manifestLen,
    int currentMax, Pointer<Uint64> outVersionPtr,
  ) {
    // TODO: An bestehende FFI-Bindung anbinden (shadowspeak_verify_update_package)
    return -5;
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

    # Finde class VaultBridge (ohne { in derselben Zeile)
    m = re.search(r'^class VaultBridge\b[^\n]*\n', content, re.MULTILINE)
    if not m:
        print("  [FEHLER] class VaultBridge nicht gefunden")
        return

    # Finde die öffnende Klammer nach der Klassendeklaration
    brace_start = content.find("{", m.end())
    if brace_start == -1:
        print("  [FEHLER] Öffnende Klammer von VaultBridge nicht gefunden")
        return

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
        print("  [FEHLER] Schließende Klammer von VaultBridge nicht gefunden")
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
        content = ensure_newline(content) + exc

    write_file(rel, content)
    print("  [OK] vault_bridge.dart: verifyUpdatePackage + UpdateVerifyException ergänzt")

# ---------------------------------------------------------------
# 3. FFI-Bindungen finden und Hinweis ausgeben
# ---------------------------------------------------------------

def check_ffi():
    print("\n  [HINWEIS] FFI-Bindungen manuell ergänzen:")
    print("    Suchen Sie die Datei mit den external-Deklarationen:")
    print("      rg -n 'external.*shadowspeak_' app/lib/")
    print("    Ergänzen Sie:")
    print("      external int shadowspeak_verify_update_package(")
    print("        Pointer<Uint8> packagePtr, int packageLen,")
    print("        Pointer<Uint8> signaturePtr, int signatureLen,")
    print("        Pointer<Uint8> manifestPtr, int manifestLen,")
    print("        int currentMaxVersion, Pointer<Uint64> outNewVersion);")
    print("      external int shadowspeak_get_max_installed_version();")
    print("      external int shadowspeak_set_max_installed_version(int version);")
    print("    Und in vault_bridge.dart die TODO-Platzhalter (_verifyUpdateNative,")
    print("    getMaxInstalledVersion, _setMaxInstalledVersion) an diese Bindungen anbinden.")

def main():
    if not (REPO_ROOT / "crates/shadowspeak-core").exists():
        print("FEHLER: Bitte im Repository-Root (~/shadowspeak) ausführen.")
        sys.exit(1)

    print(f"Backup-Verzeichnis: {BACKUP_DIR}")
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)

    print("\n[1/3] vault_v3_store.rs")
    patch_vault_v3_store()

    print("\n[2/3] vault_bridge.dart")
    patch_vault_bridge()

    print("\n[3/3] FFI-Bindungen")
    check_ffi()

    print("\n=== Fertig ===")
    print("Nächste Schritte:")
    print("  1. FFI-Bindungen in der zuständigen Datei ergänzen (siehe Hinweis)")
    print("  2. TODO-Platzhalter in vault_bridge.dart anbinden")
    print("  3. UPDATE_PUBLIC_KEY_BYTES in lib.rs durch echten Schlüssel ersetzen")
    print("  4. cargo fmt --all && cargo test --workspace --locked")
    print("  5. flutter analyze --no-pub && flutter test --no-pub --concurrency=1")

if __name__ == "__main__":
    main()
