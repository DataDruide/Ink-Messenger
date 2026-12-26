#!/usr/bin/env python3
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

RELAY_TRACE_HELPER = """const bool kRelayTraceLogs = bool.fromEnvironment(
  'SHADOWSPEAK_RELAY_TRACE',
  defaultValue: false,
);

void _relayTrace(String message) {
  if (kRelayTraceLogs) {
    debugPrint(message);
  }
}
"""


def insert_helper(source: str) -> tuple[str, bool]:
    if "const bool kRelayTraceLogs" in source:
        return source, False

    class_match = re.search(r"^class EncryptedRelaySession\b", source, re.MULTILINE)
    if class_match:
        idx = class_match.start()
        return source[:idx] + RELAY_TRACE_HELPER + "\n" + source[idx:], True

    import_matches = list(re.finditer(r"^import\s+[^;]+;\s*$", source, re.MULTILINE))
    if import_matches:
        idx = import_matches[-1].end()
        return source[:idx] + "\n\n" + RELAY_TRACE_HELPER + source[idx:], True

    return RELAY_TRACE_HELPER + "\n" + source, True


def patch_relay_client(source: str) -> tuple[str, int]:
    replacements = 0

    def repl_debug_print(match: re.Match[str]) -> str:
        nonlocal replacements
        full = match.group(0)
        arg_match = re.search(r"debugPrint\(\s*(.+)\s*\);\s*$", full, re.DOTALL)
        if not arg_match:
            return full
        arg = arg_match.group(1).strip()
        replacements += 1
        return f"_relayTrace({arg});"

    trace_call_patterns = [
        re.compile(
            r"debugPrint\(\s*'\[EncryptedRelaySession\] Abonniere WebSocket-Stream[^;]*\);",
            re.DOTALL,
        ),
        re.compile(
            r"debugPrint\(\s*'\[EncryptedRelaySession\] \$\{DateTime\.now\(\)\.toIso8601String\(\)\} Rufe websocket\.listen auf[^;]*\);",
            re.DOTALL,
        ),
        re.compile(
            r"debugPrint\(\s*'\[EncryptedRelaySession\] _sendControl:[^;]*\);",
            re.DOTALL,
        ),
        re.compile(
            r"debugPrint\(\s*'\[EncryptedRelaySession\] buildFramedPayload aufgerufen[^;]*\);",
            re.DOTALL,
        ),
        re.compile(
            r"debugPrint\(\s*'\[EncryptedRelaySession\] close\(\) aufgerufen[^;]*\);",
            re.DOTALL,
        ),
        re.compile(
            r"debugPrint\(\s*'\[openEncryptedSession\][^;]*\);",
            re.DOTALL,
        ),
        re.compile(
            r"debugPrint\(\s*'\[EncryptedRelaySession\] onDone: Verbindung geschlossen[^;]*\);",
            re.DOTALL,
        ),
    ]

    patched = source
    for pattern in trace_call_patterns:
        patched, count = pattern.subn(repl_debug_print, patched)
        replacements += count

    patched = re.sub(
        r"_relayTrace\(\s*_relayTrace\((.+)\)\s*\)",
        r"_relayTrace(\1)",
        patched,
    )

    patched, inserted = insert_helper(patched)
    if inserted:
        replacements += 1

    return patched, replacements


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Fügt kRelayTraceLogs + _relayTrace in relay_client.dart ein und gatet Trace-Logs."
    )
    parser.add_argument(
        "target",
        nargs="?",
        default="app/lib/services/relay_client.dart",
        help="Pfad zu relay_client.dart",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Nur prüfen, Datei nicht schreiben",
    )
    args = parser.parse_args()

    path = Path(args.target)
    if not path.is_file():
        print(f"Fehler: Datei nicht gefunden: {path}", file=sys.stderr)
        return 1

    original = path.read_text(encoding="utf-8")
    patched, change_count = patch_relay_client(original)

    if patched == original:
        print("Keine Änderungen nötig (bereits gepatcht oder Muster nicht gefunden).")
        return 0

    if args.check:
        print(f"[DRY-RUN] {change_count} Anpassungen in {path} vorgesehen.")
        return 0

    path.write_text(patched, encoding="utf-8")
    print(f"OK: {change_count} Anpassungen in {path} geschrieben.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
