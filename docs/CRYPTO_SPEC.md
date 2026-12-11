# ShadowSpeak Kryptografie-Spezifikation

## Status

Diese Datei inventarisiert die vorhandenen Kryptografiepfade und benennt
deren Grenzen. Der Code ist ein Prototyp und nicht unabhaengig auditiert.
Insbesondere ist der Hybrid-Key-Encapsulation-Pfad nicht in den normalen
Flutter-Invite-/Chat-Ablauf integriert.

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

`HybridKeypair` erstellt X25519- und ML-KEM-1024-Schluessel. Der Initiator
verwendet einen ephemeren X25519-Schluessel und kapselt einen ML-KEM-Secret
zum Empfaenger-Public-Bundle. Die beiden 32-Byte-Shared-Secrets werden
verkettet und mit HKDF-SHA3-256 sowie den Konstanten
`shadowspeak-v0.1-hybrid-salt` und `shadowspeak-v0.1-session-key` zu einem
32-Byte-`SessionKey` abgeleitet. ML-KEM-1024 Encapsulation Key und Ciphertext
haben jeweils 1568 Bytes.

Dieser Baustein bindet selbst keine Ed25519-Identitaet und authentisiert
keinen vollstaendigen Nachrichten-Transcript. Er beweist daher fuer sich
allein keine Peer-Identitaet und ist kein vollstaendiges
Sitzungsprotokoll. Die Flutter-App nutzt diesen Ablauf derzeit nicht, um
Chat-Sitzungsschluessel auszuhandeln.

## Live-Chat-Schluessel und Frames

Der Standardpfad leitet einen 32-Byte-Schluessel mit HKDF-SHA3-256 ab:

- IKM: Join-Secret
- Salt: Kanal-ID
- Info: `shadowspeak-v0.1-relay-session`

`RelayClient.buildSession()` setzt keinen Hybrid-Session-Key. Damit
verschluesselt der normale Chat derzeit mit dem Join-Secret-abgeleiteten
Schluessel. Die AEAD-Nonce ist 12 zufaellige Bytes. AAD hat das Format
`<channel_id>:epoch=<n>`.

Der Flutter-Frame enthaelt einen 8-Byte-Header (AAD-Laenge, Nonce-Laenge,
Ciphertext-Laenge, jeweils Big Endian), danach AAD, Nonce und Ciphertext samt
Poly1305-Tag. Der Relay sieht dieses Frame-Format und die Metadaten, aber
entschluesselt die Nutzdaten nicht.

Die Frame-Epoch steigt im Standardpfad; ein Ratchet wird jedoch nur dann
aufgerufen, wenn ein Session-Key explizit gesetzt wurde. Da der aktuelle
Invite-/Join-Ablauf keinen solchen Schluessel setzt, ist die Epoch-Aenderung
keine Schluesselrotation. Der optionale `rotate_key`-Baustein ist ausserdem
kein vollstaendiges Double-Ratchet-Protokoll und bietet keine Aussage zu
Forward Secrecy oder Post-Compromise Security im Live-Chat.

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

Ein Relay-Chat-Invite enthaelt `channel_id`, `join_secret`, Version und TTL.
Wer das Invite erhaelt, kann waehrend der TTL dem Kanal beitreten. Eine
signierte Kontakt-Invite-Pruefung authentisiert nicht automatisch die
spaetere Relay-Sitzung oder den Hybrid-Handshake.

## Nicht abgedeckte Sicherheitsgarantien

Keine der oben genannten Einzelkomponenten belegt fuer sich:

- ein integriertes, authentisiertes Ende-zu-Ende-Protokoll,
- Post-Quantum-Schutz fuer den tatsaechlich genutzten Live-Chat-Schluessel,
- Forward Secrecy, Schluesselwiederherstellung oder Post-Compromise Security,
- Schutz gegen kompromittierte Endgeraete oder Speicherabbilder,
- sichere physische Loeschung.

Vor produktiver Nutzung sind Protokollintegration, unabhaengiger Review,
gezielte Kryptografie-Tests und Release-Audits erforderlich.
