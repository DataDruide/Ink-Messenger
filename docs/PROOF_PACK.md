# ShadowSpeak – Proof Pack (v0.1)

Verifizierbare Nachweise im Repository:
1. **Unit-Tests (`cargo test -p shadowspeak-core`):**
   - `proof_hybrid_handshake_and_key_rotation`: X25519 + ML-KEM-1024 Schlüsselabgleich, AEAD-Ver-/Entschlüsselung, AAD-Tamper-Ablehnung und Key-Rotation.
   - `proof_real_pin_unlocks_and_fake_pin_shreds`: Ungültige PIN wird abgelehnt, Real-PIN entsperrt, Fake-PIN triggert `DecoyTriggered` und shreddet den Vault.
   - `proof_inactivity_kill_after_threshold`: Vault bleibt unterhalb der Schwelle erhalten und wird ab dem Schwellenwert geshreddet.
2. **End-to-End-Integrationstests (`cargo test -p tests-integration`):**
   - `e2e_hybrid_session_and_decoy_wipe`: Kombinierter Ablauf aus Vault-Unlock, Hybrid-Session, Key-Rotation und Fake-PIN-Wipe.
   - `e2e_live_relay_encrypted_frame_fail_closed_and_ttl_expiry`: Startet das echte Axum/WebSocket-Relay, prüft Ablehnung bei falschem Secret, überträgt AEAD-verschlüsselte Frames (inkl. Key-Rotation) und verifiziert TTL-Ablauf sowie Fail-Closed danach.
3. **FFI-Bibliothek & Flutter-Client (`cargo build -p shadowspeak-core` & `cd app && flutter test && flutter analyze`):**
   - Baut `libshadowspeak_core.dylib` für `VaultBridge` und prüft PIN-Setup, Real-Mode, Decoy-Mode und Relay-Session-Service in Flutter.
