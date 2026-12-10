# ShadowSpeak

Beweisorientierter Prototyp für ephemeren, hybride-post-quantum-geschützten Austausch mit lokalem Vault, Dual-PIN (Real / Fake-Decoy), Crypto-Shredding und RAM-basiertem TTL-Relay.

## Module
- `crates/shadowspeak-core`: Hybrid-Schlüsselaustausch (X25519 + ML-KEM-1024), ChaCha20-Poly1305, Key-Rotation, Argon2id-Vault, Fake-PIN-Crypto-Shredding & Inaktivitäts-Kill.
- `crates/shadowspeak-relay`: Ephemerer WebSocket/HTTP-Relay nur im RAM mit TTL-Ablauf und Fail-Closed-Prüfung.
- `tests-integration`: End-to-End-Beweistests.
- `app`: Flutter-Client (Real-Mode & Decoy-Mode).
