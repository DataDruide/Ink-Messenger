# ShadowSpeak Test- und Nachweisuebersicht

## Umfang

Die Tests belegen ausgefuehrte Codepfade und Regressionseigenschaften. Sie
sind weder formale Verifikation noch ein Kryptografie-Audit und belegen keine
Produktionssicherheit oder eine Ende-zu-Ende-Eigenschaft, die im Live-Client
nicht integriert ist.

## Ausfuehren

Im Repository-Root:

```sh
cargo test --workspace
```

In `app/`:

```sh
flutter pub get
flutter analyze
flutter test
```

## Rust-Core-Tests

`cargo test -p shadowspeak-core` fuehrt aktuell zwei Tests aus, die inline in
`crates/shadowspeak-core/src/lib.rs` registriert sind:

- `hybrid_keypair_produces_matching_session_keys`: Core-Hybrid-KEM erzeugt
  auf beiden Seiten denselben Session-Key.
- `ratchet_changes_key_and_zeroizes_source`: Core-Key-Rotation aendert den
  Schluessel und setzt den vorherigen Zustand zurueck.

`crates/shadowspeak-core/src/tests.rs` enthaelt zusaetzliche Testfunktionen,
ist derzeit aber nicht in `lib.rs` als Testmodul eingebunden und wird daher
von `cargo test` nicht ausgefuehrt. Der Integrationstest prueft separat
Vault-, AEAD- und Hybrid-Core-Pfade. Keiner dieser Rust-Tests prueft den Signal-PQXDH-Handshake des
Flutter-Live-Chats oder beweist dessen Ende-zu-Ende-Sicherheit.

## Relay- und Integrationstests

`tests-integration/tests/e2e_proofs.rs` enthaelt:

- `e2e_hybrid_session_and_decoy_preserves_vault`: Vault- und Hybrid-Core-Pfad,
  AEAD-Roundtrip, Key-Rotation und Fake-PIN-Pfad in einem Testprozess.
- `e2e_live_relay_encrypted_frame_fail_closed_and_ttl_expiry`: startet den
  Relay lokal, prueft Join-/Close-Secret-Ablehnung, Frame-Weiterleitung,
  TTL-Ablauf und erneute Ablehnung nach Ablauf.

Der Hybrid-KEM-Teil dieses Integrationstests nutzt direkt Rust-Core-
Funktionen. Er testet nicht den produktiven Flutter-Invite-/Chat-Handshake,
der separat libsignal mit Signal-PQXDH und Kyber-Prekeys verwendet.

## Flutter-Tests und Analyse

`flutter test` fuehrt die vorhandenen Widget- und Service-Tests aus;
`flutter analyze` prueft Dart-Analysefehler und Lints. Diese Pruefungen
ersetzen keine Tests auf physischen Geraeten, keine Plattform-Sicherheits-
pruefung und kein Release-Signing.

## Interpretationsgrenzen

Ein gruener Testlauf belegt nur, dass die betreffenden Testfaelle unter den
Testbedingungen bestanden wurden. Insbesondere belegt er nicht:

- korrekte TLS- oder Serverkonfiguration in einer Bereitstellung,
- Schutz vor Metadatenanalyse oder DoS,
- sichere Datenvernichtung auf realen Speichermedien,
- unabhaengige Verifikation der realen Identitaet einer Live-Chat-Gegenstelle,
- Forward Secrecy oder Post-Compromise Security des Live-Chats,
- eine unabhaengige kryptografische Bewertung des Signal-PQXDH-Pfads.
