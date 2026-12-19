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
2. Ein Chat-Invite der Version 2 enthaelt Kanal-ID, Relay-Join-Secret, TTL,
   ein Hybrid-Public-Bundle und ein zufaelliges 32-Byte-Bearer-Geheimnis.
   Das Bearer-Geheimnis bleibt im kopierten Invite und wird nicht in
   WebSocket-Frames oder Relay-Headern uebertragen. Das Relay-Join-Secret
   wird beim WebSocket-Handshake im `Sec-WebSocket-Protocol`-Header
   uebertragen.
3. Der Relay haelt Kanalzustand und weitergeleitete Binaerframes im
   Prozessspeicher. Die Clients handeln X25519/ML-KEM-1024-Schluessel ueber
   Binary-Control-Frames aus, binden das Ergebnis zusammen mit dem
   Invite-Bearer-Geheimnis an Kanal und Handshake-ID und bestaetigen den
   Schluessel per AEAD, bevor Chat-Frames angenommen werden. Das Relay
   beendet keine Client-seitige AEAD-Verschluesselung.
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
- Eingebundener X25519/ML-KEM-1024-Handshake im Chat-Invite-/Relay-Ablauf.
- Drei AEAD-Key-Confirmation-Nachrichten vor Freigabe von Chat-Frames.
- Invite-Version 2; alte Version-1-Invites und der fruehere
  Join-Secret-Schluessel-Fallback werden abgelehnt.
- Ephemerer Hybrid-Private-Key und Invite-Bearer-Geheimnis werden nach
  erfolgreicher Bestaetigung aus dem Sitzungsspeicher entfernt.
- Relay-TTL (5 bis 3600 Sekunden, Standard 900), maximal 1024 Kanaele,
  8 Verbindungen/Kanal, 64 KiB pro Frame und 256 Frames je 10 Sekunden/Kanal.
- Relay-Join-Secret-Pruefung und Ablaufkontrolle.
- Android `FLAG_SECURE` im Real-Modus und App-Backup-Regeln.
- iOS Privacy-Cover beim Wechsel in den Hintergrund und Keychain-Eintrag
  mit `WhenUnlockedThisDeviceOnly`.
- Bildschirmschoner-Sperre im Vordergrund nach 120 Sekunden ohne
  Nutzereingabe; das separate Passwort wird mit Argon2 verifiziert und nur
  als Verifier im Android-Keystore-verschluesselten Speicher bzw. in der
  iOS-Keychain abgelegt.
- Clipboard-Cleanup-Timer nach dem Kopieren eines Chat-Invites (30 Sekunden).

Diese Kontrollen reduzieren bestimmte Risiken, sind aber keine Garantie gegen
Kompromittierung, alle Betriebssystem-Backups oder Metadatenbeobachtung. Die
bestehenden Best-Effort-Methoden der Flutter-Privacy-Bridge behandeln fehlende
Plugins und Plattformfehler als No-op. Die neuen Bildschirmschoner-
Verifier-Operationen melden solche Fehler hingegen und sperren den Real-Modus
bis zur erfolgreichen Wiederherstellung.

Der Bildschirmschoner verdeckt den Real-Modus, loescht dessen Vault aber nicht.
Beim Wechsel in den Hintergrund greift weiterhin die separate Real-PIN-Sperre.
Manuelles und Decoy-Crypto-Shredding bleiben davon unberuehrt.
Der Bildschirmschoner ist eine App-Sperre und schuetzt nicht gegen ein
kompromittiertes Betriebssystem, Speicherzugriff oder Prozess-Dumps.

## Wesentliche offene Risiken

### Invite-Bearer ist keine Personenidentitaet

Der Handshake bestaetigt, dass beide Seiten das ausserhalb des Relays
geteilte, zufaellige Invite-Bearer-Geheimnis besitzen. Zusammen mit dem
hybriden KEM-Ergebnis wird daraus der Sitzungsschluessel abgeleitet. Ein
Relay, das nur Kanal-ID und Relay-Join-Secret sieht, kann damit keine
gueltige Key-Confirmation erzeugen. Das ist keine Bindung an einen
verifizierten Kontakt oder eine reale Person: Jeder, der das vollstaendige
Invite erhaelt, kann beitreten und sich als eingeladene Gegenstelle
ausgeben. Ein kompromittiertes Clipboard, ein weitergeleitetes Invite oder
ein kompromittiertes Endgeraet kann dieses Bearer-Geheimnis offenlegen.

Der Relay kann Nachrichten blockieren, verzoegern oder Handshake-Versuche
verbrauchen und damit weiterhin Denial-of-Service verursachen. Der
Handshake beweist keine unabhaengig verifizierte Ed25519-Identitaet und ist
nicht unabhaengig auditiert. Deshalb werden weder vollstaendige
Peer-Authentisierung noch Forward Secrecy oder Post-Compromise Security
zugesichert.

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

Der Relay bindet standardmaessig an `127.0.0.1:8080` und bietet selbst kein
TLS. Eine Self-Host-Vorlage mit Caddy und privatem Backend ist unter
`deploy/relay` vorhanden, aber nicht live bereitgestellt oder unabhaengig
geprueft. Die Kanal-Erstellung ist nicht authentisiert; ein prozesslokales
IP-Limit (10 Kanal-Erstellungen/Minute, maximal 4096 IP-Eintraege) und
Request-Body-Limits schuetzen nicht gegen jede Form von DoS. IP-Adressen,
Verbindungszeitpunkte, Groessen, Frequenz und Kanalnutzung bleiben
beobachtbar. Host- und Proxy-Logs koennen weitere Daten erfassen.

### Loeschung, Decoy und Backups

`crypto_shred()` ueberschreibt Dateien best-effort und entfernt sie. Das ist
keine garantierte physische Loeschung auf Flash, Copy-on-Write-Dateisystemen,
Snapshots, Journals oder Backups. Es beweist auch keine plausible
Abstreitbarkeit: Dateistrukturen, Installationsspuren und Systemartefakte
koennen sichtbar bleiben. Eine Vault-Loeschung entfernt nicht automatisch
jeden OS-KeyStore-/Keychain-Zustand. iOS verhindert keine normalen Screenshots;
ein Privacy-Cover betrifft nur die App-Ansicht im Hintergrund.

## Nicht zugesicherte Eigenschaften

- Authentisierung einer realen oder bereits verifizierten Peer-Identitaet
- Post-Quantum-Schutz des Live-Chat-Schluessels
- Forward Secrecy oder Post-Compromise Security des Live-Chats
- Null Metadaten, Anonymitaet oder Unsichtbarkeit gegen Netzwerkbeobachter
- Garantierte Loeschung oder Anti-Forensik
- Sicherheit auf kompromittierten oder entsperrten Endgeraeten
- Produktionsreife, Zertifizierung oder unabhaengiger Audit

## Voraussetzungen vor einem produktiven Einsatz

Eine unabhaengige Protokollpruefung und eine Identitaetsbindung an
verifizierte Kontakte sind weiterhin offen. Zusaetzlich sind ein
belastbarer PIN-Metadaten- und Kontakt-KDF, TLS,
Server-Hardening, sichere Release-Signierung, Fehlerbehandlung der
Privacy-Bridge und unabhaengige Audits erforderlich. Bis dahin nur mit
nicht-sensiblen Testdaten verwenden.
