# Datenschutz und Datenlebenszyklus

## Grundsatz

Das Projekt richtet standardmaessig keinen Cloud-Sync und keine Analytics ein.
Das bedeutet nicht „null Daten“ oder „null Metadaten“: Betriebssystem,
Netzwerk, Relay-Host, DNS, Reverse-Proxy und Geraete-Backups koennen weiterhin
Daten verarbeiten. Es gibt keine Garantie fuer Anonymitaet oder
Anti-Forensik.

## Lokal gespeicherte Daten

### Vault

Im App-Support-Verzeichnis liegen `shadow_vault.bin` und
`shadow_auth.meta`. Vault-Nutzdaten werden mit einem zufaelligen Master-Key
und ChaCha20-Poly1305 verschluesselt; der Master-Key ist PIN-abhaengig
verpackt. Ein Teil der PIN-Metadaten ist nicht gegen einen Offline-Angreifer
geschuetzt: Der Meta-Schluessel liegt unverschluesselt in derselben
Metadatendatei. Siehe [Threat Model](THREAT_MODEL.md).

### Kontakte

Im normalen Real-Modus speichert der Kontakt-Store die Daten in
`real_mode/contacts.enc`. Die Schluesselableitung verwendet aktuell HKDF
direkt aus Vault-PIN und Kontext, nicht einen speicherintensiven PIN-KDF.
Im Test-/Entwicklungspfad ohne PIN kann `contacts.json` unverschluesselt
verwendet werden. Keine sensiblen Kontakte in diesem Fallback ablegen.

### Identitaets-Seed

- iOS: Keychain-Eintrag mit `WhenUnlockedThisDeviceOnly`.
- Android: Seed in privaten App-Praeferenzen, mit einem Android-Keystore-
  AES-GCM-Schluessel verschluesselt.

Die Betriebssysteme verwalten diese Speicher; die App garantiert keine
Wiederherstellung oder sichere physische Loeschung auf dem Geraet.

## Relay und Chat

Der Relay haelt Kanalzustand und Frames im Arbeitsspeicher und entfernt
Kanaele bei Close oder Ablauf. TTL liegt zwischen 5 und 3600 Sekunden;
der Server-Standard ist 900 Sekunden, der Client erstellt standardmaessig
30-Sekunden-Kanaele.

Der Relay sieht mindestens IP-/Verbindungsmetadaten, Kanal-ID,
Zeitpunkte, Frame-Groessen und Verbindungsaktivitaet. Das Join-Secret
wird beim WebSocket-Aufbau im HTTP-Header `x-shadow-secret` uebertragen;
das WebSocket-Subprotocol lautet `shadow-v1`. Bei unverschluesseltem
`ws://` ist auch dieser Header auf dem Transport nicht geschuetzt.
Die Standardkonfiguration ist nur fuer lokale Entwicklung gedacht.

Der Flutter-Live-Chat verwendet libsignal mit Signal-PQXDH und
Kyber-Prekeys. Anwendungsdaten werden als Signal-PreKey- beziehungsweise
Whisper-Ciphertext uebertragen. Das Relay-Join-Secret ist nur fuer den
Kanalzugriff bestimmt und kein Schluessel zur Nachrichtenverschluesselung.

## Einladungen und Zwischenablage

Ein Chat-Invite enthaelt Relay-Origin, Kanal-ID, Join-Secret, TTL,
ein oeffentliches Signal-Bundle und den zugehoerigen Signal-
Identitaetsschluessel. Es ist ein Bearer-Geheimnis: Wer das vollstaendige
Invite kopiert oder ausliest, kann waehrend der Laufzeit versuchen,
dem Kanal beizutreten. Das Join-Secret authentisiert nicht automatisch
eine reale Person oder eine unabhaengig verifizierte Kontaktidentitaet. Nach dem Kopieren plant die App einen Clipboard-Cleanup nach
30 Sekunden. Das ist best-effort und kein Schutz gegen Clipboard-Historie,
Systemdienste, andere Apps oder manuelles Kopieren.

## Plattformmassnahmen

- Android setzt im Real-Modus `FLAG_SECURE`; das erschwert Screenshots und
  Bildschirmaufzeichnung durch normale Plattform-APIs. Es schuetzt nicht
  gegen kompromittierte Systeme oder externe Kameras.
- Android-Backup-Regeln sind im App-Projekt gesetzt. Das ersetzt keine
  Pruefung konkreter Geraete-/Hersteller-Backups.
- iOS zeigt ein Privacy-Cover beim Wechsel in den Hintergrund und setzt
  fuer den Identitaets-Seed die Keychain-Zugriffsklasse
  `WhenUnlockedThisDeviceOnly`. Normale iOS-Screenshots werden dadurch nicht
  verhindert.
- Die Flutter-Privacy-Bridge schluckt fehlende Plugin- und
  Plattformfehler teilweise. Ein Aufruf ist daher keine Bestaetigung, dass
  eine Schutzmassnahme erfolgreich angewendet wurde.

## Loeschung

`crypto_shred()` ueberschreibt betroffene Dateien mit Zufallsbytes und
entfernt sie. Flash-Wear-Leveling, Copy-on-Write, Journaling, Snapshots,
Backups und Speicherabbilder koennen alte Inhalte erhalten. Die Implementierung
verspricht keine physische Loeschung und keine forensische Unsichtbarkeit.
Fake-PIN/Decoy ist keine nachgewiesene plausible Abstreitbarkeit.

## Datenminimierung fuer Tests

Fuer Entwicklung ausschliesslich synthetische Daten verwenden. Keine echten
Kontakte, Zugangsdaten, privaten Schluessel oder vertraulichen Chat-Inhalte
in Testdateien, Relay-Logs, Clipboard oder Issue-Tracker schreiben.
