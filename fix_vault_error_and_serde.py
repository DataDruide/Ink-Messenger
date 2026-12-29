#!/usr/bin/env python3
"""Korrigiert die drei Fehler nach dem fehlerhaften Fix-Skript."""

import sys, shutil, re
from datetime import datetime
from pathlib import Path

REPO_ROOT = Path.cwd()
TIMESTAMP = datetime.now().strftime("%Y%m%d-%H%M%S")
BACKUP_DIR = REPO_ROOT / ".patch-backups" / f"fix-vault-serde-{TIMESTAMP}"

def backup_file(rel):
    src = REPO_ROOT / rel
    if not src.exists(): return None
    dst = BACKUP_DIR / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)
    return src

def read_file(rel): return (REPO_ROOT / rel).read_text(encoding="utf-8")
def write_file(rel, content): (REPO_ROOT / rel).write_text(content, encoding="utf-8")

def fix_format_string():
    rel = "crates/shadowspeak-core/src/vault.rs"
    backup_file(rel)
    content = read_file(rel)
    # Entferne VersionNotHigher aus der Formatzeichenkette
    content = re.sub(
        r'"io error: \{0\s+VersionNotHigher,\s*\}"',
        '"io error: {0}"',
        content
    )
    # Falls die Zeile anders formatiert ist
    content = content.replace("    VersionNotHigher,\n}", "}")
    write_file(rel, content)
    print("  [OK] Formatzeichenkette bereinigt")

def fix_enum_variant():
    rel = "crates/shadowspeak-core/src/vault.rs"
    backup_file(rel)
    content = read_file(rel)
    if "VersionNotHigher" in content and "pub enum VaultError" in content:
        # Prüfe, ob VersionNotHigher bereits als Variante existiert
        m = re.search(r'pub enum VaultError\s*\{([^}]*)\}', content, re.DOTALL)
        if m:
            enum_body = m.group(1)
            if "VersionNotHigher" in enum_body:
                print("  [OK] VersionNotHigher bereits in Enum")
                return
            # Füge Variante vor der schließenden Klammer ein
            new_body = enum_body.rstrip() + "\n    VersionNotHigher,\n"
            content = content[:m.start(1)] + new_body + content[m.end(1):]
            write_file(rel, content)
            print("  [OK] VersionNotHigher in Enum eingefügt")
        else:
            print("  [WARN] Enum-Body nicht gefunden")
    else:
        print("  [WARN] VaultError-Enum nicht gefunden")

def fix_serde_attr():
    rel = "crates/shadowspeak-core/src/vault_v3_store.rs"
    backup_file(rel)
    content = read_file(rel)
    # Entferne #[serde(default)] falls vorhanden
    content = re.sub(r'\s*#\[serde\(default\)\]\s*\n', '\n', content)
    write_file(rel, content)
    print("  [OK] #[serde(default)] entfernt")

def main():
    if not (REPO_ROOT / "crates/shadowspeak-core").exists():
        print("FEHLER: Bitte im Repository-Root (~/shadowspeak) ausführen.")
        sys.exit(1)
    print(f"Backup-Verzeichnis: {BACKUP_DIR}")
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    print("\n[1/3] Formatzeichenkette bereinigen")
    fix_format_string()
    print("\n[2/3] VersionNotHigher in Enum einfügen")
    fix_enum_variant()
    print("\n[3/3] #[serde(default)] entfernen")
    fix_serde_attr()
    print("\n=== Fertig ===")
    print("Jetzt kompilieren:")
    print("  cargo fmt --all")
    print("  cargo build --workspace 2>&1 | tail -30")

if __name__ == "__main__":
    main()
