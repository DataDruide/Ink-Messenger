#!/usr/bin/env python3
"""
ShadowSpeak – FFI-Anbindung für Schritt 1 (Update-Signaturprüfung)
Ergänzt lookupFunction-Aufrufe in VaultBridge und bindet TODO-Platzhalter an.
"""

import sys
import shutil
import re
from datetime import datetime
from pathlib import Path

REPO_ROOT = Path.cwd()
TIMESTAMP = datetime.now().strftime("%Y%m%d-%H%M%S")
BACKUP_DIR = REPO_ROOT / ".patch-backups" / f"update-verify-ffi-{TIMESTAMP}"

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
# FFI-Typdefinitionen + lookupFunction für Update-Verify
# ---------------------------------------------------------------

FFI_TYPEDEFS = r'''
// ------------------------------------------------------------
// Update-Verify FFI-Typdefinitionen (Schritt 1)
// ------------------------------------------------------------

typedef _VerifyUpdatePackageNative = Int32 Function(
  Pointer<Uint8> packagePtr,
  Size packageLen,
  Pointer<Uint8> signaturePtr,
  Size signatureLen,
  Pointer<Uint8> manifestPtr,
  Size manifestLen,
  Uint64 currentMaxVersion,
  Pointer<Uint64> outNewVersion,
);
typedef _VerifyUpdatePackageDart = int Function(
  Pointer<Uint8> packagePtr,
  int packageLen,
  Pointer<Uint8> signaturePtr,
  int signatureLen,
  Pointer<Uint8> manifestPtr,
  int manifestLen,
  int currentMaxVersion,
  Pointer<Uint64> outNewVersion,
);

typedef _GetMaxInstalledVersionNative = Uint64 Function();
typedef _GetMaxInstalledVersionDart = int Function();

typedef _SetMaxInstalledVersionNative = Int32 Function(Uint64 version);
typedef _SetMaxInstalledVersionDart = int Function(int version);
'''

# Ersetzt die drei TODO-Platzhalter in VaultBridge
REPLACEMENTS = {
    "_verifyUpdateNative": r'''
  int _verifyUpdateNative(
    Pointer<Uint8> packagePtr, int packageLen,
    Pointer<Uint8> signaturePtr, int signatureLen,
    Pointer<Uint8> manifestPtr, int manifestLen,
    int currentMax, Pointer<Uint64> outVersionPtr,
  ) {
    final fn = _getVerifyUpdatePackage();
    return fn(
      packagePtr, packageLen,
      signaturePtr, signatureLen,
      manifestPtr, manifestLen,
      currentMax, outVersionPtr,
    );
  }

  _VerifyUpdatePackageDart? _verifyUpdatePackageFn;
  _VerifyUpdatePackageDart _getVerifyUpdatePackage() {
    if (_verifyUpdatePackageFn != null) return _verifyUpdatePackageFn!;
    final lib = _ensureLib();
    _verifyUpdatePackageFn = lib.lookupFunction<
        _VerifyUpdatePackageNative, _VerifyUpdatePackageDart>(
      'shadowspeak_verify_update_package',
    );
    return _verifyUpdatePackageFn!;
  }
''',
    "getMaxInstalledVersion": r'''
  Future<int> getMaxInstalledVersion() async {
    final fn = _getGetMaxInstalledVersion();
    return fn();
  }

  _GetMaxInstalledVersionDart? _getMaxInstalledVersionFn;
  _GetMaxInstalledVersionDart _getGetMaxInstalledVersion() {
    if (_getMaxInstalledVersionFn != null) return _getMaxInstalledVersionFn!;
    final lib = _ensureLib();
    _getMaxInstalledVersionFn = lib.lookupFunction<
        _GetMaxInstalledVersionNative, _GetMaxInstalledVersionDart>(
      'shadowspeak_get_max_installed_version',
    );
    return _getMaxInstalledVersionFn!;
  }
''',
    "_setMaxInstalledVersion": r'''
  Future<void> _setMaxInstalledVersion(int version) async {
    final fn = _getSetMaxInstalledVersion();
    final result = fn(version);
    if (result != 0) {
      throw UpdateVerifyException('Setzen der Max-Version fehlgeschlagen ($result)');
    }
  }

  _SetMaxInstalledVersionDart? _setMaxInstalledVersionFn;
  _SetMaxInstalledVersionDart _getSetMaxInstalledVersion() {
    if (_setMaxInstalledVersionFn != null) return _setMaxInstalledVersionFn!;
    final lib = _ensureLib();
    _setMaxInstalledVersionFn = lib.lookupFunction<
        _SetMaxInstalledVersionNative, _SetMaxInstalledVersionDart>(
      'shadowspeak_set_max_installed_version',
    );
    return _setMaxInstalledVersionFn!;
  }
''',
}

def patch_vault_bridge_ffi():
    rel = "app/lib/services/vault_bridge.dart"
    backup_file(rel)
    content = read_file(rel)

    if "shadowspeak_verify_update_package" in content:
        print("  [OK] vault_bridge.dart: FFI-Anbindung bereits vorhanden")
        return

    # 1. Typdefinitionen am Ende der Datei anhängen
    content = ensure_newline(content) + FFI_TYPEDEFS + "\n"

    # 2. TODO-Platzhalter ersetzen
    for marker, replacement in REPLACEMENTS.items():
        # Suche den TODO-Block für diesen Marker
        pattern = rf'(  // TODO: An bestehende FFI-Bindung anbinden.*?\n  \}}\n)'
        # Einfacher: Ersetze die gesamte Methode anhand des Markers
        # Wir suchen nach der Methode mit dem Namen und ersetzen sie
        if marker == "_verifyUpdateNative":
            pat = r'  int _verifyUpdateNative\([^)]*\)\s*\{[^}]*return -5;\s*\}'
        elif marker == "getMaxInstalledVersion":
            pat = r'  Future<int> getMaxInstalledVersion\(\)\s*async\s*\{[^}]*return 0;\s*\}'
        elif marker == "_setMaxInstalledVersion":
            pat = r'  Future<void> _setMaxInstalledVersion\(int version\)\s*async\s*\{[^}]*// TODO[^}]*\}'
        else:
            continue

        m = re.search(pat, content)
        if m:
            content = content[:m.start()] + replacement + content[m.end():]
            print(f"  [OK] {marker} an FFI angebunden")
        else:
            print(f"  [WARN] {marker} – Platzhalter nicht gefunden, bitte manuell prüfen")

    # 3. _ensureLib-Hilfsmethode ergänzen (falls nicht vorhanden)
    if "_ensureLib" not in content:
        ensure_lib = r'''
  DynamicLibrary _ensureLib() {
    if (_lib != null) return _lib!;
    // _lib wird in _openLibrary() gesetzt; falls nicht, hier öffnen
    _lib = _openLibrary();
    return _lib!;
  }
'''
        # Vor der letzten schließenden Klammer von VaultBridge einfügen
        m = re.search(r'^class VaultBridge\b[^\n]*\n', content, re.MULTILINE)
        if m:
            brace_start = content.find("{", m.end())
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
            if brace_end != -1:
                content = content[:brace_end] + ensure_lib + content[brace_end:]
                print("  [OK] _ensureLib-Hilfsmethode ergänzt")

    write_file(rel, content)

def main():
    if not (REPO_ROOT / "app/lib/services/vault_bridge.dart").exists():
        print("FEHLER: Bitte im Repository-Root (~/shadowspeak) ausführen.")
        sys.exit(1)

    print(f"Backup-Verzeichnis: {BACKUP_DIR}")
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)

    print("\n[1/1] vault_bridge.dart FFI-Anbindung")
    patch_vault_bridge_ffi()

    print("\n=== Fertig ===")
    print("Nächste Schritte:")
    print("  1. UPDATE_PUBLIC_KEY_BYTES in lib.rs durch echten Schlüssel ersetzen")
    print("  2. cargo fmt --all && cargo test --workspace --locked")
    print("  3. cd app && flutter analyze --no-pub && flutter test --no-pub --concurrency=1")

if __name__ == "__main__":
    main()
