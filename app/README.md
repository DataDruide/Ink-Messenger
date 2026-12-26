# ShadowSpeak Flutter-App

Die App stellt den PIN-Einstieg, den lokalen Vault, den Real-/Decoy-Modus,
Kontakte und den Client fuer kurzlebige Relay-Kanaele bereit.

## Aufbau

- `lib/main.dart`: App-Einstieg und PIN-Gate
- `lib/screens/`: Vault-Setup, Onboarding, Dashboard/Chat/Kontakte/Einstellungen
  im Real-Modus sowie die Decoy-Ansicht
- `lib/services/vault_bridge.dart`: FFI-Bruecke zum Rust-Vault
- `lib/services/relay_client.dart`: Kanal-Invites, WebSocket-Frames,
  Signal-PQXDH-Sitzungseinrichtung, Signal-Nachrichtenverschluesselung
  und Sitzungsverwaltung
- `lib/services/contact_store.dart`: signierte Kontakt-Invites und lokaler
  Kontaktbestand
- `lib/services/privacy_bridge.dart`: native iOS-/Android-Privacy-Funktionen
- `lib/theme/mystic_theme.dart`: Material-3-Farb-, Text- und Navigationsthemen

## Entwicklung

```sh
flutter pub get
flutter analyze
flutter test
```

Native Builds setzen voraus, dass `shadowspeak-core` fuer die Zielplattform
gebaut und an der vom jeweiligen Plattformprojekt erwarteten Stelle abgelegt
ist. Siehe [Native Builds und Simulatoren](../docs/DEVELOPMENT.md#native-rust-bibliothek)
und [Rust-Core](../crates/shadowspeak-core/README.md).

## Relay-Adresse

Ohne Konfiguration nutzt die App `http://10.0.2.2:8080` im Android-Emulator
und `http://127.0.0.1:8080` auf anderen Plattformen. Das passt fuer lokale
Entwicklung, nicht automatisch fuer ein physisches Geraet oder einen
oeffentlichen Dienst. Der Relay muss separat gestartet werden.

## Native Datenschutzfunktionen

- Android: `FLAG_SECURE`, Clipboard-Bereinigung, Keystore-verschluesselte
  Identitaetsablage sowie deaktivierte App-Backups.
- iOS: Keychain-Eintrag mit `WhenUnlockedThisDeviceOnly`, Clipboard-
  Bereinigung, Backup-Ausschluss fuer den angefragten Pfad und ein
  Privacy-Cover beim Wechsel in den Hintergrund.

Die Plattformbruecke ist best-effort und ersetzt weder ein kompromissfreies
Betriebssystem noch eine unabhaengige Plattformpruefung. Insbesondere kann
iOS normale Screenshots nicht generell verhindern.

## Bekannte Grenzen

Der Flutter-Live-Chat verwendet libsignal mit Signal-PQXDH und
Kyber-Prekeys. Anwendungsnachrichten werden als Signal-PreKey- bzw.
Whisper-Ciphertext uebertragen. Das Relay-Join-Secret dient nur dem
Kanalzugriff und ist kein Nachrichtenverschluesselungsschluessel.

Der separate X25519/ML-KEM-1024-Hybrid-KEM im Rust-Core ist nicht das
Handshake-Protokoll des Live-Chats. Siehe
[Kryptografie-Spezifikation](../docs/CRYPTO_SPEC.md).
