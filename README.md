# ShadowSpeak

ShadowSpeak ist ein experimenteller Messenger-Prototyp mit lokalem Vault,
kurzlebigen Relay-Kanaelen und einem Rust-Kryptografie-Core. Das Projekt
untersucht datensparsame Kommunikation und trennt bewusst Client, Kryptografie
und Relay.

> **Status:** Forschungs- und Entwicklungsprototyp, nicht unabhaengig auditiert
und nicht fuer den Schutz produktiver oder lebenswichtiger Kommunikation
freigegeben. Die vorhandenen Kryptografiebausteine sind noch nicht zu einem
vollstaendig authentisierten Hybrid-Handshake im Live-Invite-Ablauf verbunden.
Details stehen im [Threat Model](docs/THREAT_MODEL.md).

## Projektstruktur

| Pfad | Inhalt |
|---|---|
| [`app/`](app/README.md) | Flutter-App, Vault-Oberflaeche, Kontakte und Relay-Client |
| [`crates/shadowspeak-core/`](crates/shadowspeak-core/README.md) | Rust-Kryptografie, Vault und native FFI |
| [`crates/shadowspeak-relay/`](crates/shadowspeak-relay/README.md) | HTTP/WebSocket-Relay mit kurzlebigem RAM-Zustand |
| [`tests-integration/`](tests-integration/README.md) | Integrationstests fuer Core und Relay |
| [`docs/`](docs/ARCHITECTURE.md) | Architektur, Entwicklung, Kryptografie, Datenschutz und Bedrohungsmodell |
| [`scripts/run_demo.sh`](scripts/run_demo.sh) | Lokaler Relay- und macOS-Demo-Start |

## Funktionen im Prototyp

- Flutter-Oberflaeche mit Dashboard, Chat, Kontakten und Einstellungen im
  Real-Modus sowie separater Decoy-Ansicht.
- Rust-Core mit X25519, ML-KEM-1024, HKDF-SHA3-256,
  ChaCha20-Poly1305, Ed25519-Signaturen und Key-Rotation.
- Lokaler PIN-Vault mit getrenntem Real-/Fake-PIN-Pfad und
  Inaktivitaetspruefung.
- Kontakt-Einladungen mit Signaturpruefung; Kontakte koennen im Real-Modus
  verschluesselt gespeichert werden.
- Relay-Kanaele mit TTL, Authentisierung per Join-Secret, Limits und
  WebSocket-Frame-Weiterleitung.
- Plattformbruecke fuer Backup-Ausschluss, Clipboard-Bereinigung,
  Screenshot-Schutz auf Android und Identitaetsspeicherung in Keychain bzw.
  Android Keystore.

Diese Liste beschreibt implementierte Bausteine, nicht eine unabhaengige
Sicherheitszertifizierung oder eine Garantie fuer vollstaendige Ende-zu-Ende-
Authentisierung. Siehe [Kryptografie-Spezifikation](docs/CRYPTO_SPEC.md) und
[Datenschutz & Datenlebenszyklus](docs/PRIVACY.md).

## Voraussetzungen

- Rust stable und Cargo
- Flutter/Dart gemaess [`app/pubspec.yaml`](app/pubspec.yaml)
- Android Studio/Android SDK und NDK fuer Android
- Xcode und CocoaPods fuer iOS

Native Builds benoetigen ausserdem eine fuer das Zielsystem gebaute
`shadowspeak-core`-Bibliothek. Die Plattformhinweise stehen in
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Tests und statische Pruefungen

```sh
cargo test --workspace
cd app
flutter pub get
flutter analyze
flutter test
```

Die Tests sind nachvollziehbare Regressionstests, kein formaler Beweis fuer
Kryptografie oder Produktionssicherheit. Die Testabdeckung ist in
[docs/PROOF_PACK.md](docs/PROOF_PACK.md) beschrieben.

## Lokaler Relay

Der Relay-Prozess bindet standardmaessig nur an `127.0.0.1:8080`:

```sh
cargo run -p shadowspeak-relay
```

Android-Emulatoren verwenden standardmaessig `10.0.2.2:8080`; andere Clients
verwenden `127.0.0.1:8080`. Fuer echte Geraete muss die Relay-Adresse explizit
auf einen erreichbaren Server gesetzt werden. Der Relay stellt selbst kein
TLS bereit und darf nicht ungeschuetzt in ein oeffentliches Netz exponiert
werden. Siehe [Relay-Dokumentation](crates/shadowspeak-relay/README.md).

## Sicherheits- und Privatsphaerenhinweise

- Netzwerk- und Betriebssystem-Metadaten wie IP-Adresse, Verbindungszeitpunkt,
  Datenmenge und Geraetezustand werden durch den Prototyp nicht unsichtbar.
- Der Live-Chat leitet seinen AEAD-Schluessel derzeit aus dem Join-Secret und
  der Kanal-ID ab. Der separate X25519/ML-KEM-Handshake ist im FFI und in
  Tests vorhanden, wird aber im Chat-Invite-Ablauf nicht ausgehandelt.
- Das Ueberschreiben und Loeschen von Dateien ist auf Flash-Speichern,
  Copy-on-Write-Dateisystemen, Snapshots und Backups keine garantierte
  physische Datenvernichtung.
- Fake-PIN/Decoy-Modus ist keine nachgewiesene plausible Abstreitbarkeit.
- Standardmaessig werden keine Cloud-Dienste oder Analytics eingerichtet;
  Infrastruktur, Betriebssystem und Netzwerk koennen trotzdem Metadaten
  verarbeiten.

Weitere Details und Restrisiken: [Threat Model](docs/THREAT_MODEL.md).
