# shadowspeak-core

Rust-Core fuer ShadowSpeak: Kryptografiebausteine, lokalen Vault und C-ABI
fuer die Flutter-App.

## Bereiche

- `crypto.rs`: X25519/ML-KEM-1024 Key Encapsulation, HKDF-SHA3-256,
  ChaCha20-Poly1305, Relay-Schluesselableitung und Key-Rotation.
- `vault.rs`: lokaler PIN-Vault mit Real-/Fake-PIN-Pfaden und best-effort
  Dateiueberschreibung.
- `lib.rs`: C-ABI-Funktionen fuer Vault, AEAD, Kontakt-Signaturen und
  Plattformintegration.
- `tests.rs`: Unit-/Regressionstests fuer die einzelnen Bausteine.

## Tests und Build

```sh
cargo test -p shadowspeak-core
cargo build -p shadowspeak-core
```

Native Builds fuer Flutter benoetigen zusaetzliche Rust-Targets und
plattformspezifische Linker. Siehe
[Native Builds](../../docs/DEVELOPMENT.md#native-rust-bibliothek).

## Sicherheitsgrenzen

Der X25519/ML-KEM-1024-Hybrid-KEM ist ein eigenstaendiger Core-Baustein.
Er ist nicht das Handshake-Protokoll des Flutter-Live-Chats. Dieser
verwendet libsignal mit Signal-PQXDH und Kyber-Prekeys. Das Relay-
Join-Secret dient ausschliesslich dem Relay-Kanalzugriff und leitet
keinen Chat-Schluessel ab.

Der Vault-Meta-Schluessel wird aktuell in derselben Metadatendatei
gespeichert, deren PIN-Hashes er verschluesselt. Details:
[Kryptografie-Spezifikation](../../docs/CRYPTO_SPEC.md) und
[Threat Model](../../docs/THREAT_MODEL.md).

Das Crate ist nicht unabhaengig auditiert und nicht fuer produktive
Sicherheitszusagen freigegeben.
