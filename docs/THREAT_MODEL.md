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

1. Die Flutter-App erstellt beziehungsweise liest Vault- und Kontaktdateien
   im lokalen App-Speicher. Native iOS-/Android-Schnittstellen verwalten
   einen Identitäts-Seed und Privacy-Funktionen.
2. Das Chat-Invite enthält Relay-Origin, Kanal-ID, Relay-Join-Secret, TTL,
   öffentliches Signal-Bundle und Signal-Identitätsschlüssel. Das
   Relay-Join-Secret wird beim WebSocket-Handshake zur Kanalzulassung
   verwendet. Es ist kein Schlüssel zur Nachrichtenverschlüsselung.
3. Der Flutter-Live-Chat richtet mit libsignal eine Signal-Sitzung über
   Signal-PQXDH und Kyber-Prekeys ein. Die Gegenstellenidentität wird gegen
   den im Invite enthaltenen Signal-Schlüssel geprüft. Anwendungsdaten
   werden als Signal-PreKey- beziehungsweise Whisper-Ciphertext übertragen.
   Der Relay leitet binäre Frames weiter und beendet die Client-seitige
   Nachrichtenverschlüsselung nicht.
4. Der separate X25519/ML-KEM-1024-Hybrid-KEM-Baustein im Rust-Core ist
   nicht das Handshake-Protokoll des Flutter-Live-Chats.
5. Betriebssystem, Netzwerk, DNS, Server-Host, Reverse-Proxy und physischer
   Zugriff liegen außerhalb der Kontrolle der Flutter-App.

## Angreifer und Annahmen

Beruecksichtigt werden neugierige Netzwerkbetreiber, ein neugieriger oder
kompromittierter Relay-Host, gestohlene lokale Dateien sowie verlorene oder
entsperrte Endgeraete. Nicht als geloest gelten ein kompromittiertes
Betriebssystem, Root-/Jailbreak-Zugriff, Keylogging, Speicherabbilder,
Schadsoftware, externe Kameraaufnahmen oder erzwungene Offenlegung.

## Implementierte Kontrollen

- Signal-Sitzungseinrichtung im Flutter-Live-Chat über libsignal,
  Signal-PQXDH und Kyber-Prekeys.
- Vergleich der Gegenstellenidentität mit dem im Invite enthaltenen
  Signal-Identitätsschlüssel.
- Signal-PreKey- und Whisper-Ciphertext für verschlüsselte Anwendungsframes.
- Relay-TTL (5 bis 3600 Sekunden, Standard 900), maximal 1024 Kanäle,
  8 Verbindungen/Kanal, 64 KiB pro Frame und 256 Frames je 10 Sekunden/Kanal.
- Relay-Join-Secret-Prüfung und Ablaufkontrolle.
- Android \`FLAG_SECURE\` im Real-Modus und App-Backup-Regeln.
- iOS Privacy-Cover beim Wechsel in den Hintergrund und Keychain-Eintrag
  mit \`WhenUnlockedThisDeviceOnly\`.
- Bildschirmschoner-Sperre im Vordergrund nach 120 Sekunden ohne
  Nutzereingabe; das separate Passwort wird mit Argon2 verifiziert und
  als Verifier im geschützten Plattform-Speicher abgelegt.
- Clipboard-Cleanup nach dem Kopieren eines Chat-Invites; die Bereinigung
  ist best-effort.
- Temporäre native FFI-Puffer und ausgewählte Flutter-Nachrichtenpuffer
  werden gezielt geleert.

Signal-Sitzungen und die zugehörigen Stores werden flüchtig im
Arbeitsspeicher gehalten und beim Sitzungsabbau freigegeben. Die verwendete
libsignal-Version implementiert für bestimmte Schlüsseltypen explizites
Zeroizing beim Drop, darunter PreKey-, SignedPreKey- und bestimmte
Ratchet-Schlüsselmaterialien. Für IdentityKeyPair und SessionRecord wurde
keine entsprechende eigene Drop-/Zeroize-Implementierung festgestellt.
Eine vollständige physische Überschreibung sämtlicher Schlüsselkopien und
Sitzungsdaten im Prozessspeicher kann daher nicht garantiert werden.

Diese Kontrollen reduzieren bestimmte Risiken, sind aber keine Garantie
gegen Kompromittierung, alle Betriebssystem-Backups oder Metadatenbeobachtung.
Die Best-Effort-Methoden der Flutter-Privacy-Bridge können fehlende Plugins
und Plattformfehler teilweise als No-op behandeln. Die
Bildschirmschoner-Verifier-Operationen melden solche Fehler hingegen und
sperren den Real-Modus bis zur erfolgreichen Wiederherstellung.

Der Bildschirmschoner verdeckt den Real-Modus, löscht dessen Vault aber nicht.
Beim Wechsel in den Hintergrund greift weiterhin die separate Real-PIN-Sperre.
Der ausdrücklich ausgelöste Panic-Wipe bleibt davon unberührt; der Decoy-Pfad
löscht keine Daten. Der Bildschirmschoner ist eine App-Sperre und schützt
nicht gegen ein kompromittiertes Betriebssystem, Speicherzugriff oder
Prozess-Dumps.

## Wesentliche offene Risiken

### Invite und Signal-Identität

Das Invite enthält einen Signal-Identitätsschlüssel und ein öffentliches
Signal-Bundle. Der Client vergleicht die Gegenstellenidentität mit dem
Schlüssel aus dem Invite. Das bindet die Sitzung an den im Invite
transportierten Schlüssel, aber nicht an eine unabhängig verifizierte
reale Person. Jeder, der ein vollständiges Invite erhält, kann versuchen,
sich als eingeladene Gegenstelle anzumelden. Weiterleitung,
Clipboard-Kompromittierung oder Endgerätekompromittierung können
Invite-Daten offenlegen.

Der Live-Pfad verwendet libsignal mit Signal-PQXDH und Kyber-Prekeys.
Der separate X25519/ML-KEM-1024-Hybrid-KEM-Baustein im Rust-Core ist
nicht das Handshake-Protokoll des Flutter-Live-Chats. Die gesamte
Anwendung und Protokollintegration sind nicht unabhängig auditiert.
Daraus wird keine vollständige Post-Quantum-Sicherheitsgarantie
für die Anwendung abgeleitet.

Der Relay kann Nachrichten blockieren, verzögern oder Verbindungen
stören und damit weiterhin Denial-of-Service verursachen.

### Lokaler Vault und PIN-Metadaten

`shadow_vault.bin` wird mit einem zufaelligen Master-Key verschluesselt; der
Master-Key wird PIN-abhaengig verpackt. Der Schluessel fuer die
AEAD-Verschluesselung der PIN-Hash-Metadaten wird mit Argon2id aus PIN und
einem in `shadow_auth.meta` gespeicherten 16-Byte-Salt abgeleitet
(m=65536 KiB, t=3, p=1, Domain `shadowspeak-vault-meta-key-v1`). Der
Schluessel selbst wird nicht in der Datei gespeichert. Der PIN-Hash wird
mit derselben Argon2id-Konfiguration, aber separater Domain
(`shadowspeak-vault-pin-hash-v1`) abgeleitet. Ein Angreifer mit einer Kopie
der Datei muss den PIN weiterhin offline raten, aber die Kosten pro Versuch
sind durch die Argon2id-Parameter bestimmt und nicht durch einen
mitgespeicherten Schluessel. Die Parameter sind gepinnt und nicht
unabhaengig bewertet.

### Kontaktdatei

Die Kontaktdatei wird im normalen Real-Modus verschluesselt; die
Schluesselableitung verwendet Argon2id aus PIN und dem Vault-Salt
(m=65536 KiB, t=3, p=1, Domain `shadowspeak-contacts-key-v1`). Eine
kopierte Kontaktdatei erlaubt Offline-Raten gegen einen schwachen PIN,
aber die Kosten pro Versuch sind durch die Argon2id-Parameter bestimmt.
Ein Entwicklungs-/Testpfad ohne PIN kann unverschluesseltes JSON verwenden.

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

- Authentisierung einer realen oder unabhängig verifizierten Peer-Identität.
- Unabhängig auditierte Post-Quantum-Sicherheit der gesamten
  Live-Kommunikation und Anwendung.
- Unabhängig nachgewiesene Forward Secrecy oder Post-Compromise Security
  für die konkrete App-Integration.
- Null Metadaten, Anonymität oder Unsichtbarkeit gegen Netzwerkbeobachter.
- Garantierte Löschung oder Anti-Forensik.
- Vollständige Bereinigung sämtlicher Schlüsselkopien aus dem Prozessspeicher.
- Sicherheit auf kompromittierten oder entsperrten Endgeräten.
- Produktionsreife, Zertifizierung oder unabhängiger Audit.

## Voraussetzungen vor einem produktiven Einsatz

Eine unabhaengige Protokollpruefung und eine Identitaetsbindung an
verifizierte Kontakte sind weiterhin offen. Zusaetzlich sind ein
belastbarer PIN-Metadaten- und Kontakt-KDF, TLS,
Server-Hardening, sichere Release-Signierung, Fehlerbehandlung der
Privacy-Bridge und unabhaengige Audits erforderlich. Bis dahin nur mit
nicht-sensiblen Testdaten verwenden.
