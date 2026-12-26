# ShadowSpeak

**Ein experimenteller Messenger-Prototyp mit lokalem Tresor, kurzlebigem Relay und einem eigenständigen Rust-Kryptografie-Core.**

ShadowSpeak ist ein Forschungs- und Entwicklungsprojekt für private digitale Kommunikation. Die Anwendung verbindet eine Flutter-Oberfläche mit nativen Plattformfunktionen, einem Rust-Core und einem separaten Relay-Server.

Das Projekt untersucht eine Architektur, bei der lokale Datenhaltung, kryptografische Funktionen und Nachrichtenweiterleitung voneinander getrennt sind.

> **Projektstatus:** ShadowSpeak ist ein experimenteller Entwicklungsprototyp. Es liegt kein unabhängiges Sicherheits- oder Kryptografie-Audit vor. Die Anwendung ist nicht für den Schutz produktiver, lebenswichtiger oder besonders sensibler Kommunikation freigegeben.

## Projektüberblick

ShadowSpeak besteht aus mehreren technischen Komponenten:

| Komponente | Aufgabe |
|---|---|
| `app/` | Flutter-Anwendung, Tresor-Oberfläche, Kontakte und Relay-Client |
| `crates/shadowspeak-core/` | Rust-Kryptografie, Tresorfunktionen und native FFI-Schnittstelle |
| `crates/shadowspeak-relay/` | HTTP- und WebSocket-Relay für kurzlebige Kanäle |
| `crates/shadowspeak-backend/` | Backend-Funktionen |
| `crates/shadowspeak-network/` | Netzwerkbezogene Entwicklungsfunktionen |
| `tests-integration/` | Integrationstests |
| `docs/` | Architektur, Kryptografie, Datenschutz und Bedrohungsmodell |

## Funktionen im Prototyp

### Lokaler Tresor

Der Rust-Core enthält eine lokale Tresorimplementierung mit getrennten Real- und Fake-PIN-Pfaden.

Zum dokumentierten Funktionsumfang gehören:

- PIN-basierter Zugang.
- Getrennte Real- und Decoy-Pfade.
- Verschlüsselte Tresor-Nutzdaten.
- PIN-Verifikation mit Argon2.
- Schlüssel- und Geheimnisbereinigung unter anderem mit Zeroize.
- Ein ausdrücklich ausgelöster Panic-Wipe als separater Löschpfad.

Der Decoy-PIN löscht keine Daten. Destruktive Löschung erfolgt getrennt und ausdrücklich über Panic-Wipe. Auch dieser Löschpfad garantiert keine physische Entfernung auf Flash-Speichern, Snapshots oder Backups. PIN-Metadaten und Schlüsselverwaltung besitzen bekannte Einschränkungen, die im Threat Model beschrieben werden.

### Kontakte

Die Flutter-Anwendung enthält eine lokale Kontaktverwaltung.

Im regulären Real-Modus werden Kontaktdaten verschlüsselt gespeichert. Die derzeit dokumentierte Schlüsselableitung des Kontakt-Stores verwendet HKDF direkt aus Vault-PIN und Kontext. Sie verwendet dafür keinen speicherintensiven PIN-KDF.

Ein Entwicklungs- und Testpfad ohne PIN kann Klartextdateien verwenden. Dieser Fallback ist nicht für sensible Kontaktdaten vorgesehen.

Die lokale Speicherung eines Kontakts ist nicht gleichbedeutend mit einer vollständigen Authentisierung der späteren Chat-Verbindung.

### Chat und Relay

ShadowSpeak enthält einen Relay-Client und einen eigenständigen Relay-Server auf Basis von Rust, Axum und Tokio.

Der Relay unterstützt:

- Erstellen kurzlebiger Kanäle.
- WebSocket-Verbindungen.
- Authentisierung beim Beitritt über ein Join-Secret.
- Zeitlich begrenzte Kanäle.
- Begrenzungen für Kanäle, Verbindungen und Frames.
- Weiterleitung binärer Frames zwischen verbundenen Clients.
- Manuelles Schließen und automatisches Ablaufen von Kanälen.

Der Relay hält Kanalzustand und Frame-Warteschlangen im Arbeitsspeicher des laufenden Prozesses. Er ist nicht als dauerhafter Chatverlaufsspeicher ausgelegt.

Die Kanal-Erstellung selbst ist nicht authentisiert. Das Join-Secret ist ein Bearer-Geheimnis: Wer es besitzt, kann grundsätzlich versuchen, dem betreffenden Kanal beizutreten.

**Netzwerkhinweis:** Der Relay-Prozess stellt selbst keine TLS-Verschlüsselung bereit. Für den öffentlichen Betrieb ist eine vorgeschaltete TLS- und Netzwerkschutzkonfiguration erforderlich. Eine entsprechende Self-Hosting-Vorlage befindet sich unter `deploy/relay/`.

### Kryptografie im Rust-Core

Das Crate `shadowspeak-core` enthält unter anderem folgende kryptografische Bausteine:

| Zweck | Im Core vorhandener Baustein |
|---|---|
| Klassischer Schlüsselaustausch | X25519 |
| Post-Quantum-Key-Encapsulation | ML-KEM-1024 |
| Schlüsselableitung | HKDF-SHA3-256 |
| Authentifizierte Verschlüsselung | ChaCha20-Poly1305 |
| Kontakt-Invite-Signaturen | Ed25519 |
| PIN-Hashing | Argon2 |

Diese Tabelle beschreibt vorhandene Implementierungen im Rust-Core. Der aktive Flutter-Live-Chat verwendet libsignal mit Signal-PQXDH und Kyber-Prekeys. Nachrichten werden als Signal-PreKey- beziehungsweise Whisper-Ciphertext übertragen. Der separate X25519/ML-KEM-Hybrid-KEM-Baustein des Rust-Core ist nicht das Handshake-Protokoll des Live-Chats. Die Integration ist nicht unabhängig auditiert.

### Plattformintegration

Die Anwendung besitzt native Integrationspunkte für Android und iOS.

Dazu gehören unter anderem:

- Android-Screenshot-Schutz über `FLAG_SECURE`.
- Native Clipboard-Bereinigung.
- Plattformspezifische Speicherung eines Identitäts-Seeds.
- iOS-Keychain-Integration.
- Ein iOS-Hintergrund-Cover.
- Funktionen zum Ausschluss bestimmter App-Daten von Backups.

Die tatsächliche Wirksamkeit hängt von Betriebssystem, Geräteverhalten und erfolgreicher Ausführung der nativen Funktionen ab. Fehler einzelner Privacy-Bridge-Aufrufe werden teilweise als No-op behandelt. Deshalb kann die App nicht für jede Maßnahme eine erfolgreiche Aktivierung garantieren.

## Gruppenkommunikation

ShadowSpeak enthält Gruppenmodelle und eine lokale Speicherung von Gruppenmetadaten. Die Gruppenoberfläche kann Gruppen vorbereiten und verwalten.

Für die eigentliche Gruppenkommunikation wird eine MLS-basierte Architektur untersucht. Ein isolierter Post-Quantum-MLS-Prototyp ist nicht mit einer vollständig integrierten Gruppenkommunikation in der Flutter-Anwendung gleichzusetzen.

**Gruppennachrichten sind derzeit nicht als vollständiger MLS-Kommunikationsablauf in der App freigegeben.**

## Technische Sicherheitsgrenzen

ShadowSpeak macht derzeit ausdrücklich keine folgenden Zusagen:

- Keine garantierte Anonymität.
- Keine unabhängig geprüfte Ende-zu-Ende-Sicherheitsgarantie für den gesamten Live-Chat.
- Keine nachgewiesene Post-Quantum-Sicherheit der gesamten Anwendung.
- Keine Garantie gegen forensische Wiederherstellung gelöschter Daten.
- Keine Garantie gegen kompromittierte Betriebssysteme oder Endgeräte.
- Keine vollständige Absicherung gegen Metadatenanalyse.
- Keine unabhängige Sicherheitszertifizierung.

Die Trennung von Relay, Client und Rust-Core ist eine Architekturentscheidung. Sie allein beweist weder die Sicherheit aller Datenflüsse noch die korrekte Integration sämtlicher kryptografischer Bausteine.

Weitere technische Details und bekannte Einschränkungen stehen in:

- [Threat Model](docs/THREAT_MODEL.md)
- [Kryptografie-Spezifikation](docs/CRYPTO_SPEC.md)
- [Datenschutz und Datenlebenszyklus](docs/PRIVACY.md)

## Entwicklung und Tests

ShadowSpeak verwendet Flutter und Dart für die Anwendung sowie Rust für kryptografische und serverseitige Komponenten.

### Rust

Im Repository-Root:

```bash
cargo fmt --all -- --check
cargo test --workspace --locked
```

### Flutter

Im Verzeichnis `app/`:

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --concurrency=1
```

Ein erfolgreicher Testlauf belegt ausschließlich die jeweils ausgeführten Testfälle und Codepfade. Er ersetzt weder ein unabhängiges Sicherheits-Audit noch Tests auf allen unterstützten Plattformen und Produktionskonfigurationen.

### Native Builds

Ein Host-Build des Rust-Cores erzeugt nicht automatisch eine für Android oder iOS geeignete Bibliothek. Für mobile Plattformen sind passende Rust-Targets und plattformspezifische Build- und Link-Konfigurationen erforderlich.

Details stehen in der [Entwicklungsanleitung](docs/DEVELOPMENT.md).

## Weiterführende Dokumentation

- [Architektur](docs/ARCHITECTURE.md)
- [Kryptografie-Spezifikation](docs/CRYPTO_SPEC.md)
- [Threat Model](docs/THREAT_MODEL.md)
- [Datenschutz und Datenlebenszyklus](docs/PRIVACY.md)
- [Entwicklungsanleitung](docs/DEVELOPMENT.md)
- [Test- und Nachweisübersicht](docs/PROOF_PACK.md)
- [Bedienungsanleitung](docs/USER_GUIDE.md)

## Projektphilosophie

ShadowSpeak verfolgt einen überprüfbaren Entwicklungsansatz: Sicherheitsfunktionen sollen nicht nur behauptet, sondern durch nachvollziehbaren Code, reproduzierbare Tests und transparente Dokumentation belegt werden.

Der Anspruch ist nicht, bereits heute perfekte Sicherheit zu versprechen. Ziel ist eine Architektur, deren Funktionen, Grenzen und offene Entwicklungsarbeiten sichtbar bleiben.

**ShadowSpeak – Privacy by Design als überprüfbares Entwicklungsziel.**
