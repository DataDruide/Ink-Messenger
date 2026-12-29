#!/usr/bin/env python3
"""Behebt die vier Rust-Compilefehler nach Schritt 1."""

import sys, shutil, re
from datetime import datetime
from pathlib import Path

REPO_ROOT = Path.cwd()
TIMESTAMP = datetime.now().strftime("%Y%m%d-%H%M%S")
BACKUP_DIR = REPO_ROOT / ".patch-backups" / f"fix-rust-errors-{TIMESTAMP}"

def backup_file(rel):
    src = REPO_ROOT / rel
    if not src.exists(): return None
    dst = BACKUP_DIR / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)
    return src

def read_file(rel): return (REPO_ROOT / rel).read_text(encoding="utf-8")
def write_file(rel, content): (REPO_ROOT / rel).write_text(content, encoding="utf-8")

# Fix 1: VaultError-Import in vault_v3_store.rs
def fix_vault_error_import():
    rel = "crates/shadowspeak-core/src/vault_v3_store.rs"
    backup_file(rel)
    content = read_file(rel)
    if "use crate::vault::VaultError" in content:
        print("  [OK] VaultError-Import bereits vorhanden")
        return
    # Nach den ersten use-Zeilen einfügen
    lines = content.split("\n")
    insert_idx = 0
    for i, line in enumerate(lines):
        if line.startswith("use "):
            insert_idx = i + 1
    lines.insert(insert_idx, "use crate::vault::VaultError;")
    write_file(rel, "\n".join(lines))
    print("  [OK] VaultError-Import ergänzt")

# Fix 2: max_installed_version in new()
def fix_struct_initializer():
    rel = "crates/shadowspeak-core/src/vault_v3_store.rs"
    backup_file(rel)
    content = read_file(rel)
    if "max_installed_version: 0," in content:
        print("  [OK] max_installed_version bereits initialisiert")
        return
    pat = r'(pub fn new\(base_dir: impl AsRef<Path>\) -> Self \{\s*Self \{\s*base_dir: base_dir\.as_ref\(\)\.to_path_buf\(\),)'
    m = re.search(pat, content, re.DOTALL)
    if m:
        content = content[:m.end()] + "\n            max_installed_version: 0," + content[m.end():]
        write_file(rel, content)
        print("  [OK] max_installed_version in new() ergänzt")
    else:
        print("  [WARN] new()-Initialisierer nicht gefunden – bitte manuell prüfen")

# Fix 3: Doppelter ed25519_dalek-Import in lib.rs
def fix_duplicate_import():
    rel = "crates/shadowspeak-core/src/lib.rs"
    backup_file(rel)
    content = read_file(rel)
    # Entferne die Zeile mit nur Signature, Verifier, VerifyingKey (unsere)
    pat = r'^use ed25519_dalek::\{Signature, Verifier, VerifyingKey\};\s*$'
    m = re.search(pat, content, re.MULTILINE)
    if m:
        content = content[:m.start()] + content[m.end():]
        print("  [OK] Doppelter ed25519_dalek-Import entfernt")
    # Ergänze Signature in der bestehenden Zeile
    pat2 = r'use ed25519_dalek::\{Signer, SigningKey, Verifier, VerifyingKey\};'
    if re.search(pat2, content):
        content = re.sub(pat2, 'use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};', content)
        print("  [OK] Signature in bestehenden Import ergänzt")
    write_file(rel, content)

# Fix 4: VersionNotHigher prüfen
def check_version_not_higher():
    rel = "crates/shadowspeak-core/src/vault.rs"
    content = read_file(rel)
    if "VersionNotHigher" in content:
        print("  [OK] VaultError::VersionNotHigher existiert")
        return
    # Füge Variante hinzu
    pat = r'(pub enum VaultError \{[^}]*)(\})'
    m = re.search(pat, content, re.DOTALL)
    if m:
        content = content[:m.start(2)] + "    VersionNotHigher,\n" + content[m.start(2):]
        write_file(rel, content)
        print("  [OK] VaultError::VersionNotHigher ergänzt")
    else:
        print("  [WARN] VaultError-Enum nicht gefunden")

def main():
    if not (REPO_ROOT / "crates/shadowspeak-core").exists():
        print("FEHLER: Bitte im Repository-Root (~/shadowspeak) ausführen.")
        sys.exit(1)
    print(f"Backup-Verzeichnis: {BACKUP_DIR}")
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    print("\n[1/4] VaultError-Import")
    fix_vault_error_import()
    print("\n[2/4] max_installed_version in new()")
    fix_struct_initializer()
    print("\n[3/4] Doppelter ed25519_dalek-Import")
    fix_duplicate_import()
    print("\n[4/4] VersionNotHigher prüfen")
    check_version_not_higher()
    print("\n=== Fertig ===")
    print("Jetzt kompilieren:")
    print("  cargo fmt --all")
    print("  cargo build --workspace 2>&1 | tail -30")

if __name__ == "__main__":
    main()
