# ShadowSpeak Kryptografie-Spezifikation

## Status und Geltungsbereich

Diese Datei beschreibt die im Repository vorhandenen Kryptografiepfade.
Sie unterscheidet ausdrücklich zwischen dem aktiven Flutter-Live-Chat und
separaten Rust-Core-Bausteinen.

Die Implementierung ist nicht unabhaengig auditiert. Die Beschreibung
dokumentiert den aktuellen Codezustand und ist keine Sicherheitszertifizierung
oder Garantie fuer produktiven Einsatz.

## Kryptografische Bausteine

| Zweck | Implementierung |
|---|---|
| Live-Chat-Sitzungseinrichtung | libsignal / Signal-PQXDH |
| Post-Quantum-Prekeys im Signal-Bundle | Kyber-Prekeys |
| Rust-Core-Hybrid-KEM | X25519 und ML-KEM-1024 |
| Rust-Core-KDF | HKDF-SHA3-256 |
| Rust-Core-AEAD | ChaCha20-Poly1305 |
| Kontakt-Invite-Signaturen | Ed25519 |
| Vault-PIN-Hash | Argon2 mit Bibliotheks-Standardparametern |

Die tatsaechlichen Abhaengigkeitsversionen stehen in den jeweiligen
Cargo-Manifesten und in `app/pubspec.yaml`.

## Aktiver Flutter-Live-Chat

### Signal-Bundle und Sitzungseinrichtung

Der Flutter-Client verwendet ueber die native FFI-Schnittstelle einen
SignalEndpoint aus `shadowspeak-core`. Dieser erstellt ein Signal-Bundle
mit Identitaetsschluessel, klassischem Prekey, Signed Prekey und
Kyber-Prekey.

Die Signaturen der Prekeys werden mit dem Signal-Identitaetsschluessel
gebildet. Der oeffentliche Teil des Bundles wird in das Chat-Invite
aufgenommen.

Beim Beitritt:

1. Der Client liest das Signal-Bundle und den erwarteten Peer-
   Identitaetsschluessel aus dem Invite.
2. Er validiert die Invite-Felder und vergleicht den enthaltenen
   Identitaetsschluessel mit dem erwarteten Wert.
3. Der SignalEndpoint prueft die Bundle-Identitaet und richtet mit
   libsignal eine Sitzung ueber Signal-PQXDH ein.
4. Die anschliessenden verschluesselten Proof-Nachrichten bestaetigen
   die Sitzung und die erwartete Gegenstellenidentitaet.
5. Erst nach erfolgreichem Abschluss des Proof-Ablaufs wird die Sitzung
   fuer den normalen Chatverkehr freigegeben.

Der Proof-Ablauf verwendet Initialisierungs-, Host-, Guest- und
Final-Proof-Nachrichten. Die Proof-Daten sind an die Kanal-ID und eine
Handshake-ID gebunden.

Die Gegenstellenidentitaet wird mit dem im Invite enthaltenen
Signal-Identitaetsschluessel verglichen. Das ist eine technische
Schluesselpruefung innerhalb dieses Ablaufs. Sie beweist nicht die
reale Identitaet einer Person und ersetzt keine unabhaengige
Verifikation eines Kontakts, beispielsweise ueber einen getrennten
Sicherheitsvergleich.

### Nachrichtenverschluesselung

Nach der Sitzungseinrichtung verwendet der Live-Chat libsignal fuer
die Nachrichtenverschluesselung und -entschluesselung. Akzeptiert
werden Signal-PreKey- und Whisper-Ciphertext.

Der Relay leitet die verschluesselten Anwendungsdaten weiter. Er besitzt
nicht die privaten Signal-Sitzungsschluessel und kann die Chat-Nutzdaten
aus dem Relay-Code heraus nicht entschluesseln.

Das Relay-Join-Secret ist kein Nachrichten- oder Sitzungsschluessel.
Es dient ausschliesslich zur Autorisierung des Zugriffs auf den
kurzlebigen Relay-Kanal.

## Chat-Invites und Relay-Zugriff

Der Invite-Parser akzeptiert derzeit die Versionen 3 und 4.

Ein Invite enthaelt insbesondere:

- Invite-Version
- Relay-Kanal-ID
- Relay-Join-Secret
- TTL
- oeffentliches Signal-Bundle
- Signal-Identitaetsschluessel
- bei Version 4 zusaetzlich den Relay-Origin

Version 3 verwendet den beim Aufruf uebergebenen Relay-Endpunkt.
Version 4 enthaelt den Relay-Origin direkt im Invite. Der Client
validiert den Relay-Endpunkt vor der Verwendung.

Das Join-Secret ist ein Bearer-Geheimnis. Wer ein vollstaendiges,
gueltiges Invite erhaelt, kann waehrend der Kanal-Laufzeit versuchen,
dem Relay-Kanal beizutreten. Das Invite ist deshalb vertraulich zu
behandeln.

Beim WebSocket-Aufbau sendet der Client das Join-Secret im HTTP-Header
`x-shadow-secret`. Das WebSocket-Subprotocol lautet `shadow-v1`.
Das Secret dient der Relay-Zugriffskontrolle und wird nicht als
Chat-Schluessel verwendet.

Bei unverschluesseltem HTTP beziehungsweise WebSocket kann das
Join-Secret auf dem Transport mitgelesen werden. Fuer externe
Verbindungen ist daher ein korrekt konfigurierter HTTPS-/WSS-Endpunkt
erforderlich.

## Separater Hybrid-KEM im Rust-Core

`shadowspeak-core` enthaelt einen eigenstaendigen Hybrid-KEM-Baustein
mit X25519 und ML-KEM-1024. Die beiden Verfahren werden kombiniert
und die resultierenden Shared Secrets mit HKDF-SHA3-256 weiterverarbeitet.
Als AEAD steht unter anderem ChaCha20-Poly1305 zur Verfuegung.

Dieser Baustein ist von der oben beschriebenen Signal-Sitzungseinrichtung
des Flutter-Live-Chats zu unterscheiden. Er ist nicht der Schluesselaustausch,
mit dem der aktuelle Flutter-Chat seine Signal-Sitzung aufbaut.

Die Existenz und erfolgreiche Tests dieses Core-Bausteins belegen daher
nicht, dass der Flutter-Live-Chat einen eigenen X25519/ML-KEM-1024-
Handshake oder einen daraus abgeleiteten Chat-Schluessel verwendet.

## Vault und PIN-Verarbeitung

Der lokale Vault verwendet ChaCha20-Poly1305 zur Verschluesselung der
Vault-Nutzdaten. Ein zufaelliger Master-Key wird PIN-abhaengig verpackt.

Die PIN-Pruefung und die Schluesselableitung fuer Vault-Metadaten und
Kontakte verwenden Argon2id mit projektweit gepinnten Parametern:
m=65536 KiB, t=3, p=1. Die Domain-Separation erfolgt ueber zusaetzliche
Kontextbytes im Salt (`shadowspeak-vault-meta-key-v1`,
`shadowspeak-vault-pin-hash-v1`, `shadowspeak-contacts-key-v1`).
Der Vault-Salt ist 16 Bytes und wird in `shadow_auth.meta` gespeichert.
Die Parameter sind bewusst gepinnt; eine Aenderung macht bestehende
Vaults und Kontaktdateien unlesbar, sofern keine Migrationslogik
implementiert wird.

Die PIN-Metadaten und deren Schluesselablage muessen im Zusammenhang
mit dem Threat Model betrachtet werden. Insbesondere liegt der
Metadaten-Schluessel nach dem derzeit dokumentierten Speicherformat
unverschluesselt in derselben `shadow_auth.meta`-Datei wie die
verschluesselten Metadaten. Das bietet keinen ausreichenden Schutz
gegen einen Angreifer, der diese Datei vollstaendig kopiert.

Details zu den konkreten Vault-Dateien und Risiken stehen im
[Threat Model](THREAT_MODEL.md) und in der
[Datenschutzdokumentation](PRIVACY.md).

## Kontakte

Kontakt-Invites verwenden Ed25519-Signaturen. Die Signaturpruefung
belegt, dass die Invite-Daten zum verwendeten Signaturschluessel passen.
Sie beweist fuer sich allein nicht die reale Identitaet einer Person.

Der Kontakt-Store verschluesselt die Kontaktdatei im normalen
Real-Modus, wenn ein Vault-PIN bereitgestellt wird. Die aktuelle
Kontakt-Schluesselableitung verwendet HKDF direkt aus PIN und Kontext;
sie verwendet dafuer keinen separaten speicherintensiven PIN-KDF.
Ein schwacher PIN kann deshalb Offline-Raten erleichtern.

Im Test- und Entwicklungspfad kann ohne bereitgestellten PIN eine
unverschluesselte `contacts.json` verwendet werden. Dieser Fallback
ist nicht fuer sensible Kontaktdaten vorgesehen.

## Speicherbereinigung und Sitzungsabbau

Signal-Sitzungen werden im Arbeitsspeicher gehalten und beim
Sitzungsabbau freigegeben. Fuer bestimmte Schluesseltypen implementiert
die verwendete libsignal-Version explizites Zeroizing beim Drop.
Auch temporaere FFI-Puffer sowie Flutter-Nachrichtenpuffer werden
gezielt bereinigt.

Eine vollstaendige physische Ueberschreibung saemtlicher
Schluesselkopien und Sitzungsdaten im Prozessspeicher kann jedoch
nicht garantiert werden. Kopien in Laufzeitumgebungen, Bibliotheken,
Speicherabbildern oder Betriebssystemkomponenten koennen ausserhalb
der Kontrolle der Anwendung liegen.

## Decoy und Panic-Wipe

Ein Decoy-PIN loest den Decoy-Modus aus. Die Decoy-Erkennung ist
vom destruktiven Loeschvorgang getrennt und loest nicht automatisch
einen Crypto-Shred aus.

Die destruktive Datenbereinigung erfolgt ueber die ausdrueckliche
Panic-Wipe-Funktion. Diese invalidiert zunaechst aktive Sitzungen und
versucht danach, den Vault sowie zugehoerige lokale Geheimnisse und
Speichereintraege zu entfernen.

Schlaegt die Sitzungsinvalidierung fehl, wird der Crypto-Shred und
die explizite Entfernung der Vault-Datei in der Sequenz uebersprungen.
Weitere Loeschversuche fuer Identitaets-Seed, Screensaver-Verifier,
Backend-Speicher und Profilalias werden dennoch ausgefuehrt.

Dateiueberschreibung und Loeschung garantieren keine physische
Vernichtung. Flash-Wear-Leveling, Copy-on-Write, Journaling,
Snapshots, Backups und Speicherabbilder koennen alte Inhalte erhalten.

## Nicht belegte Sicherheitsgarantien

Der aktuelle Implementierungsstand belegt fuer sich allein nicht:

- die reale Identitaet einer Gegenstelle ohne unabhaengige Verifikation,
- die Sicherheit eines kompromittierten Endgeraets,
- vollstaendige physische Loeschung aller Daten und Schluesselkopien,
- Anonymitaet gegenueber Relay-Host, Netzwerk oder Reverse-Proxy,
- Schutz vor allen Metadatenanalysen oder Denial-of-Service-Angriffen,
- eine unabhaengig auditierte Gesamtimplementierung,
- dass der separate Rust-Core-Hybrid-KEM den Live-Chat absichert.

Die Signal-PQXDH-Sitzungseinrichtung mit Kyber-Prekeys ist der
tatsaechliche Live-Chat-Pfad. Ihre konkreten Sicherheitsgarantien
haengen von der verwendeten libsignal-Version, deren Konfiguration,
der korrekten Integration und der unabhaengigen Pruefung des
Gesamtsystems ab.

Vor einem produktiven Einsatz sind ein unabhaengiger Protokoll- und
Kryptografie-Review, gezielte Tests der FFI-Grenzen, Plattformpruefungen
sowie ein Release-Audit erforderlich.
