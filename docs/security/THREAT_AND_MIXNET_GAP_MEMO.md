# Threat & Mixnet Gap Memo

Stand: 2026-12-27  
Scope: `shadowspeak` (Flutter/Dart FFI-Services + Rust-Core-Anbindung)

## 1. Was aktuell belegt ist
- **FFI-Speicherhygiene (statisch + lokal):** Alle fünf `zeroAndFreeNative*`-Pfade in `app/lib/services/ffi_zeroize.dart` nullen vor Deallokation; `scripts/check_ffi_memory_hygiene.sh` blockt Roh-`calloc.free`/`malloc.free` außerhalb der Helper-Datei und prüft die Helper dynamisch.
- **Lokaler Commit-Gate:** `.git/hooks/pre-commit` führt das Hygiene-Skript vor lokalen Commits aus.
- **Dart-Analyse & Unit-/Widget-Tests:** `flutter analyze` und `flutter test` laufen lokal grün.

## 2. Was ausdrücklich NICHT belegt ist (Gaps)
- **Kein produktives Mixnet:** `relay_client.dart` ist FFI-seitig gehärtet, bietet aber kein Batching/Mixing über unabhängige Knoten, keine bewiesene Traffic-Indistinguishability unter Last und keine Sybil-/Eclipse-Garantien.
- **Kein Bunker-/OS-Schutz:** Keine Zusicherung gegen kompromittiertes OS, Kernel-Exploits, Swap/Hibernation oder Hardware-Seitenkanäle.
- **Kein lückenloses Zeroize im Managed Heap:** Dart-`String`-Instanzen, Zwischenkopien (`Uint8List`), JSON-Decoder-Puffer und `outPtr`-Daten vor dem Kopieren in den Managed Heap unterliegen GC- und Allocator-Semantik (Restrisiko).
- **Kein CI-Zwang bis zum Merge:** Solange der Workflow nicht als Required Check auf `main` liegt, ist der Schutz nicht repo-weit erzwungen.

## 3. Akzeptierte Restrisiken (bis Gegenmaßnahme greift)
- Metadaten-Korrelation (Zeitpunkt, Frequenz, IP/ASN) über Relay-Verbindungen.
- Kurzzeitige Kopien sensitiver Payloads im Dart-/VM-Heap während Serialisierung.
