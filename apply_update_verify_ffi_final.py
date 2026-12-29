#!/usr/bin/env python3
"""
ShadowSpeak – FFI-Anbindung für Schritt 1 (final)
Prüft auf Typdefinitionen, ersetzt TODO-Platzhalter anhand exakter Muster.
"""

import sys
import shutil
import re
from datetime import datetime
from pathlib import Path

REPO_ROOT = Path.cwd()
TIMESTAMP = datetime.now().strftime("%Y%m%d-%H%M%S")
BACKUP_DIR = REPO_ROOT / ".patch-backups" / f"update-verify-ffi-final-{TIMESTAMP}"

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

# Ersetzt die drei TODO-Blöcke anhand der exakten Zeilen aus der Diagnose
REPLACEMENTS = [
    # getMaxInstalledVersion (Zeilen 2035-2036)
    (
        r'  Future<int> getMaxInstalledVersion\(\) async \{\n    // TODO: An bestehende FFI-Bindung anbinden\n    return 0;\n  \}',
        r'''  Future<int> getMaxInstalledVersion() async {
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
  }'''
    ),
    # _setMaxInstalledVersion (Zeilen 2040 ff.)
    (
        r'  Future<void> _setMaxInstalledVersion\(int version\) async \{\n    // TODO: An bestehende FFI-Bindung anbinden\n  \}',
        r'''  Future<void> _setMaxInstalledVersion(int version) async {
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
  }'''
    ),
    # _verifyUpdateNative (Zeilen 2049-2050)
    (
        r'  int _verifyUpdateNative\(\n    Pointer<Uint8> packagePtr, int packageLen,\n    Pointer<Uint8> signaturePtr, int signatureLen,\n    Pointer<Uint8> manifestPtr, int manifestLen,\n    int currentMax, Pointer<Uint64> outVersionPtr,\n  \) \{\n    // TODO: An bestehende FFI-Bindung anbinden \(shadowspeak_verify_update_package\)\n    return -5;\n  \}',
        r'''  int _verifyUpdateNative(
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
  }'''
    ),
]

def patch_vault_bridge_ffi():
    rel = "app/lib/services/vault_bridge.dart"
    backup_file(rel)
    content = read_file(rel)

    changed = False

    # 1. Typdefinitionen anhängen (nur wenn nicht vorhanden)
    if "_VerifyUpdatePackageNative" not in content:
        content = ensure_newline(content) + FFI_TYPEDEFS + "\n"
        print("  [OK] FFI-Typdefinitionen angehängt")
        changed = True
    else:
        print("  [OK] FFI-Typdefinitionen bereits vorhanden")

    # 2. TODO-Blöcke ersetzen
    for pat, repl in REPLACEMENTS:
        m = re.search(pat, content, re.DOTALL)
        if m:
            content = content[:m.start()] + repl + content[m.end():]
            print(f"  [OK] TODO-Block ersetzt ({pat[:40]}...)")
            changed = True
        else:
            print(f"  [WARN] TODO-Block nicht gefunden: {pat[:60]}...")

    # 3. _ensureLib ergänzen (nur wenn nicht vorhanden)
    if "_ensureLib" not in content:
        ensure_lib = r'''
  DynamicLibrary _ensureLib() {
    if (_lib != null) return _lib!;
    _lib = _openLibrary();
    return _lib!;
  }
'''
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
                changed = True

    if changed:
        write_file(rel, content)
        print("  [OK] vault_bridge.dart gespeichert")
    else:
        print("  [OK] Keine Änderungen nötig")

def main():
    if not (REPO_ROOT / "app/lib/services/vault_bridge.dart").exists():
        print("FEHLER: Bitte im Repository-Root (~/shadowspeak) ausführen.")
        sys.exit(1)

    print(f"Backup-Verzeichnis: {BACKUP_DIR}")
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)

    print("\n[1/1] vault_bridge.dart FFI-Anbindung (final)")
    patch_vault_bridge_ffi()

    print("\n=== Fertig ===")
    print("Nächste Schritte:")
    print("  1. UPDATE_PUBLIC_KEY_BYTES in lib.rs durch echten Schlüssel ersetzen")
    print("  2. cargo fmt --all && cargo test --workspace --locked")
    print("  3. cd app && flutter analyze --no-pub && flutter test --no-pub --concurrency=1")

if __name__ == "__main__":
    main()
