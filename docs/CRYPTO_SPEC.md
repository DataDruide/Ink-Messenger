# ShadowSpeak Kryptografie-Spezifikation

## Status

Diese Datei inventarisiert die vorhandenen Kryptografiepfade und benennt
deren Grenzen. Der Code ist ein Prototyp und nicht unabhaengig auditiert.

## Kryptografische Bausteine

| Zweck | Implementierung |
|---|---|
| Klassischer Schluesselaustausch | X25519 |
| Post-Quantum KEM | ML-KEM-1024 |
| KDF | HKDF-SHA3-256 |
| AEAD | ChaCha20-Poly1305 |
| Kontakt-Invite-Signatur | Ed25519 |
| Vault-PIN-Hash | `Argon2::default()` |

Die tatsaechlichen Abhaengigkeitsversionen stehen in
[`crates/shadowspeak-core/Cargo.toml`](../crates/shadowspeak-core/Cargo.toml).

## Hybrid-Key-Encapsulation im Rust-Core

`HybridKeypair` erstellt X25519- und ML-KEM-1024-Schluessel. Pro Einladung
erzeugt der Kanal-Ersteller ein ephemeres Schluesselpaar; die Version-2-
Einladung enthaelt dessen Public-Bundle und ein zufaelliges 32-Byte-
Invite-Bearer-Geheimnis. Der Einladende kapselt ein ML-KEM-Secret und
verwendet einen ephemeren X25519-Schluessel. Die beiden 32-Byte-
Shared-Secrets werden mit HKDF-SHA3-256 sowie
`shadowspeak-v0.1-hybrid-salt` und `shadowspeak-v0.1-session-key` zu einem
32-Byte-Hybrid-Session-Key abgeleitet. ML-KEM-1024 Encapsulation Key und
Ciphertext haben jeweils 1568 Bytes.

Der Rust-Core leitet den Chat-Schluessel anschliessend erneut mit
HKDF-SHA3-256 ab: IKM ist der Hybrid-Session-Key konkateniniert mit dem
Invite-Bearer-Geheimnis, Salt ist die Kanal-ID und Info ist
`shadowspeak-v0.1-invite-bound-session` konkateniniert mit einer zufaelligen
16-Byte-Handshake-ID. Beide Seiten bestaetigen den resultierenden Schluessel
mit verschluesselten Rollenbeweisen des Erstellers, Einladenden und finalen
Ack. Bis zum gueltigen finalen Ack werden keine Chat-Frames entschluesselt
oder gesendet.

Das Invite-Bearer-Geheimnis wird nicht an das Relay gesendet. Dadurch kann
ein Relay, das nur das Relay-Join-Secret besitzt, keine gueltige
Key-Confirmation erzeugen. Das Geheimnis ist ein Bearer-Token: Jeder, der
das vollstaendige Invite erhaelt, kann beitreten. Der Ablauf bindet keine
Ed25519-Kontaktidentitaet und bestaetigt keine reale Person. Der ephemere
Private-Key des Erstellers wird nach erfolgreicher Bestaetigung verworfen;
die Einladung ist danach verbraucht. Dies ersetzt keinen unabhaengigen
Protokoll- oder Kryptografie-Audit.

## Live-Chat-Schluessel und Frames

Der Standardpfad nutzt den im Invite-Handshake ausgehandelten und bestaetigten
32-Byte-Schluessel. Das Relay-Join-Secret dient ausschliesslich zum
WebSocket-Kanalzugriff; es ist kein Fallback-Schluessel fuer Chatdaten.
Einladungen der Version 1 werden fail-closed abgelehnt. Die AEAD-Nonce ist
12 zufaellige Bytes. AAD hat das Format
`<channel_id>:epoch=<n>`.

Der Flutter-Frame enthaelt einen 8-Byte-Header (AAD-Laenge, Nonce-Laenge,
Ciphertext-Laenge, jeweils Big Endian), danach AAD, Nonce und Ciphertext samt
Poly1305-Tag. Der Relay sieht dieses Frame-Format und die Metadaten, aber
entschluesselt die Nutzdaten nicht.

Der Live-Client dreht den Session-Key bei aktivierter Epoch-Rotation mit dem
Rust-HKDF-Ratchet weiter. Dies ist kein vollstaendiges Double-Ratchet-
Protokoll und belegt weder Forward Secrecy noch Post-Compromise Security.

## Vault

Der Vault verschluesselt den Inhalt mit ChaCha20-Poly1305 und einem zufaelligen
Master-Key. Dieser wird mit einem PIN-abhaengig abgeleiteten Schluessel
verpackt. Die PIN-Pruefung nutzt `Argon2::default()` mit zufaelligem Salt;
das Projekt setzt keine eigenen Parameterwerte fest.

Die PIN-Hash-Metadaten werden ebenfalls AEAD-verschluesselt. Der dazu
verwendete zufaellige Metadaten-Schluessel liegt jedoch unverschluesselt am
Anfang derselben `shadow_auth.meta`-Datei. Die Metadatenverschluesselung
schuetzt Hashes daher nicht vor einem Angreifer, der diese Datei kopiert.
Siehe [Threat Model](THREAT_MODEL.md).

## Kontakte und Einladungen

Kontakt-Invites verwenden Ed25519-Signaturen. Die Kontaktdatei wird im
Real-Modus verschluesselt, wenn ein Vault-PIN bereitgestellt wird. Der
aktuelle Kontakt-KDF leitet den Schluessel mit HKDF direkt aus PIN und
Kontext ab; es gibt hier keinen separaten speicherintensiven PIN-KDF.
Ein schwacher PIN kann Offline-Raten ermoeglichen.

Ein Relay-Chat-Invite der Version 2 enthaelt `channel_id`, `join_secret`,
Version, TTL, `hybrid_public_bundle` und `invite_secret`. Wer das vollstaendige
Invite erhaelt, kann waehrend der TTL beitreten. Die Handshake-Bestaetigung
beweist nur den Besitz des Bearer-Geheimnisses; sie authentisiert nicht
automatisch eine verifizierte Kontaktidentitaet.

## Nicht abgedeckte Sicherheitsgarantien

Keine der oben genannten Einzelkomponenten belegt fuer sich:

- die reale oder bereits verifizierte Identitaet der Gegenstelle,
- Post-Quantum-Schutz fuer den tatsaechlich genutzten Live-Chat-Schluessel,
- Forward Secrecy, Schluesselwiederherstellung oder Post-Compromise Security,
- Schutz gegen kompromittierte Endgeraete oder Speicherabbilder,
- sichere physische Loeschung.

Vor produktiver Nutzung sind unabhaengiger Protokoll-Review, gezielte
Kryptografie-Tests und Release-Audits erforderlich.
