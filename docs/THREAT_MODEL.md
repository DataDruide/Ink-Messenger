# ShadowSpeak Threat Model

## Status und Geltungsbereich

ShadowSpeak ist ein Entwicklungsprototyp ohne unabhaengiges Kryptografie-,
Plattform- oder Protokoll-Audit. Dieses Dokument beschreibt den aktuellen
Codezustand, nicht zugesicherte Produkteigenschaften. Die Einschraenkungen
gelten auch dann, wenn einzelne Bausteine starke Standardverfahren verwenden.

## Schutzgueter

- Inhalte vor unbefugtem Zugriff auf Relay und Netzwerk schuetzen.
- Lokale Vault-Daten im Ruhezustand verschluesseln.
- Kontakt- und Einladungsdaten moeglichst lokal halten.
- Kurzlebige Relay-Kanaele und begrenzte Ressourcen nutzen.
- Fehler bei AEAD-Authentisierung und ungueltige Relay-Secrets ablehnen.

## Systemgrenzen und Datenfluss

1. Die Flutter-App erstellt bzw. liest Vault- und Kontaktdateien im lokalen
   App-Speicher. Native iOS-/Android-Schnittstellen verwalten einen
   Identitaets-Seed und Privacy-Funktionen.
2. Ein Chat-Invite enthaelt Kanal-ID, Join-Secret und TTL. Das Secret wird
   beim WebSocket-Handshake im `Sec-WebSocket-Protocol`-Header uebertragen.
3. Der Relay haelt Kanalzustand und weitergeleitete Binaerframes im
   Prozessspeicher. Er beendet keine Client-seitige AEAD-Verschluesselung.
4. Betriebssystem, Netzwerk, DNS, Server-Host, Reverse-Proxy und physischer
   Zugriff liegen ausserhalb der Kontrolle der Flutter-App.

## Angreifer und Annahmen

Beruecksichtigt werden neugierige Netzwerkbetreiber, ein neugieriger oder
kompromittierter Relay-Host, gestohlene lokale Dateien sowie verlorene oder
entsperrte Endgeraete. Nicht als geloest gelten ein kompromittiertes
Betriebssystem, Root-/Jailbreak-Zugriff, Keylogging, Speicherabbilder,
Schadsoftware, externe Kameraaufnahmen oder erzwungene Offenlegung.

## Implementierte Kontrollen

- AEAD mit ChaCha20-Poly1305, zufaelligen 12-Byte-Nonces und AAD.
- X25519/ML-KEM-1024 Hybrid-Key-Encapsulation als Rust-Core-Funktion.
- Relay-TTL (5 bis 3600 Sekunden, Standard 900), maximal 1024 Kanaele,
  8 Verbindungen/Kanal, 64 KiB pro Frame und 256 Frames je 10 Sekunden/Kanal.
- Relay-Join-Secret-Pruefung und Ablaufkontrolle.
- Android `FLAG_SECURE` im Real-Modus und App-Backup-Regeln.
- iOS Privacy-Cover beim Wechsel in den Hintergrund und Keychain-Eintrag
  mit `WhenUnlockedThisDeviceOnly`.
- Clipboard-Cleanup-Timer nach dem Kopieren eines Chat-Invites (30 Sekunden).

Diese Kontrollen reduzieren bestimmte Risiken, sind aber keine Garantie gegen
Kompromittierung, alle Betriebssystem-Backups oder Metadatenbeobachtung. Die
Flutter-Privacy-Bridge behandelt fehlende Plugins und Plattformfehler als
No-op; ein erfolgreicher Dart-Aufruf beweist daher nicht, dass die native
Massnahme wirksam war.

## Wesentliche offene Risiken

### Live-Chat ist nicht an den Hybrid-Handshake angeschlossen

Der Rust-Core bietet einen X25519/ML-KEM-1024-Ablauf, aber der normale
Flutter-Invite erzeugt keine Hybrid-Session-Keys. Der Live-Client leitet
stattdessen den AEAD-Schluessel mit HKDF-SHA3-256 aus Join-Secret und
Kanal-ID ab. Die Epoch-Aenderung bindet sich an AAD; im Standardpfad wird
kein Session-Ratchet-Schluessel weitergedreht. Damit sind weder ein
authentisierter hybrider Peer-Handshake noch Forward Secrecy des Live-Chats
nachgewiesen.

### Lokaler Vault und PIN-Metadaten

`shadow_vault.bin` wird mit einem zufaelligen Master-Key verschluesselt; der
Master-Key wird PIN-abhaengig verpackt. Der aktuelle Code speichert den
Schluessel fuer die AEAD-Verschluesselung der PIN-Hash-Metadaten als erste
32 Bytes in derselben `shadow_auth.meta`-Datei. Ein Angreifer mit einer Kopie
dieser Datei kann die PIN-Hash-Metadaten entschluesseln und offline raten.
Der PIN-Hash verwendet `Argon2::default()`, aber es gibt keine projektspezifisch
konfigurierte Sicherheitsstufe oder unabhaengige Bewertung.

### Kontaktdatei

Die Kontaktdatei wird im normalen Real-Modus verschluesselt; die
Schluesselableitung verwendet aktuell HKDF direkt auf PIN und Kontext und
keinen speicherintensiven PIN-KDF. Eine kopierte Kontaktdatei kann deshalb
Offline-Raten gegen einen schwachen PIN erlauben. Ein Entwicklungs-/Testpfad
ohne PIN kann unverschluesseltes JSON verwenden.

### Relay und Metadaten

Der Relay bindet standardmaessig an `127.0.0.1:8080` und bietet kein TLS.
Oeffentliche Bereitstellung ohne eine korrekt konfigurierte TLS- und
Netzwerkschicht ist nicht sicher. Die Kanal-Erstellung ist nicht
authentisiert; Ressourcenlimits schuetzen nicht gegen jede Form von DoS.
IP-Adressen, Verbindungszeitpunkte, Groessen, Frequenz und Kanalnutzung
bleiben beobachtbar. Host- und Proxy-Logs koennen weitere Daten erfassen.

### Loeschung, Decoy und Backups

`crypto_shred()` ueberschreibt Dateien best-effort und entfernt sie. Das ist
keine garantierte physische Loeschung auf Flash, Copy-on-Write-Dateisystemen,
Snapshots, Journals oder Backups. Es beweist auch keine plausible
Abstreitbarkeit: Dateistrukturen, Installationsspuren und Systemartefakte
koennen sichtbar bleiben. Eine Vault-Loeschung entfernt nicht automatisch
jeden OS-KeyStore-/Keychain-Zustand. iOS verhindert keine normalen Screenshots;
ein Privacy-Cover betrifft nur die App-Ansicht im Hintergrund.

## Nicht zugesicherte Eigenschaften

- Vollstaendige Ende-zu-Ende-Authentisierung im Live-Chat
- Post-Quantum-Schutz des Live-Chat-Schluessels
- Forward Secrecy oder Post-Compromise Security des Live-Chats
- Null Metadaten, Anonymitaet oder Unsichtbarkeit gegen Netzwerkbeobachter
- Garantierte Loeschung oder Anti-Forensik
- Sicherheit auf kompromittierten oder entsperrten Endgeraeten
- Produktionsreife, Zertifizierung oder unabhaengiger Audit

## Voraussetzungen vor einem produktiven Einsatz

Hybrid-Handshake und Peer-Identitaetsbindung muessen in den tatsaechlichen
Invite-/Chat-Ablauf integriert und durch Protokolltests abgesichert werden.
Zusaetzlich sind ein belastbarer PIN-Metadaten- und Kontakt-KDF, TLS,
Server-Hardening, sichere Release-Signierung, Fehlerbehandlung der
Privacy-Bridge und unabhaengige Audits erforderlich. Bis dahin nur mit
nicht-sensiblen Testdaten verwenden.
