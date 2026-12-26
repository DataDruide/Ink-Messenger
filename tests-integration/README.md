# tests-integration

Rust-Integrationstests fuer `shadowspeak-core` und `shadowspeak-relay`.

## Ausfuehren

```sh
cargo test -p tests-integration
```

## Abgedeckte Szenarien

- Hybrid-KEM, AEAD und Key-Rotation in einem Rust-Testprozess
- Real-/Fake-PIN-Verhalten und Vault-Dateioperationen in einem Temp-Verzeichnis
- Lokaler Axum-/WebSocket-Relay, falsches Secret, Frame-Weiterleitung und TTL

Der Hybrid-KEM-Test verwendet Rust-Core-APIs direkt. Er ist kein
Ende-zu-Ende-Test des Flutter-Invite-/Chat-Protokolls. Der Flutter-
Live-Client besitzt einen separaten Signal-Handshake mit libsignal,
Signal-PQXDH und Kyber-Prekeys; dieser wird durch diese Rust-Integrationstests
nicht getestet. Die Tests sind kein Sicherheits-Audit und belegen keine
Produktionssicherheit.

Weitere Details stehen in [PROOF_PACK.md](../docs/PROOF_PACK.md).
