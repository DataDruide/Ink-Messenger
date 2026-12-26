# ShadowSpeak Architektur

## Komponenten

```text
Flutter-App
  ├─ VaultBridge ── Rust shadowspeak-core (C ABI)
  ├─ ContactStore ─ Rust-Krypto-FFI
  ├─ RelayClient ── HTTP + WebSocket ── shadowspeak-relay
  └─ PrivacyBridge ─ native iOS / Android
```

### Flutter-App

Die App verwaltet PIN-Einstieg, Real-/Decoy-Ansicht, Real-Modus mit
Dashboard/Chat/Kontakten/Einstellungen, Kontakt-Invites und Relay-Verbindung.
Chat-Zustand wird in der Client-Session verwaltet; die App ist kein
Cloud-Synchronisationsdienst.

### Rust-Core

`shadowspeak-core` stellt Rust-Implementierungen fuer AEAD,
Schluesselableitung, Hybrid-KEM, Invite-Signaturen und lokalen Vault bereit.
Das Crate erzeugt `rlib`, `staticlib` und `cdylib`. Flutter bindet
plattformabhaengig native Bibliotheken ueber FFI ein.

### Relay

`shadowspeak-relay` stellt HTTP-Endpunkte fuer Kanaele sowie einen
WebSocket-Endpunkt fuer Frame-Weiterleitung bereit. Kanalzustand und
Broadcast-Queues leben nur im Prozessspeicher. Der Relay kann aus seiner
Implementierung heraus keine Chat-Frames entschluesseln.

### Native Plattformbruecke

Android implementiert unter anderem `FLAG_SECURE`, Clipboard-Cleanup
und die Keystore-gestuetzte Verschluesselung des Identitaets-Seeds.
iOS implementiert Clipboard-Cleanup, ein Hintergrund-Cover, einen
Backup-Ausschluss fuer den angegebenen Pfad und einen Keychain-Eintrag.
Fehler der Dart-Privacy-Bridge werden teilweise als No-op behandelt; die
Anwendung kann den Erfolg jeder nativen Massnahme daher nicht verlaesslich
anzeigen.

## Datenfluss eines Relay-Chats

1. Der Client fordert mit `POST /channels` einen Kanal an.
2. Der Relay gibt Kanal-ID und zufaelliges Join-Secret zurueck.
3. Der Client kodiert beide Werte in ein Invite; dieses ist ein
   Bearer-Geheimnis.
4. Teilnehmer verbinden sich ueber `GET /ws/:id`. Das Relay-Join-Secret
   wird im HTTP-Header `x-shadow-secret` uebermittelt; das WebSocket-
   Subprotocol lautet `shadow-v1`.
5. Der Flutter-Client richtet mit libsignal eine Signal-Sitzung ueber
   Signal-PQXDH und Kyber-Prekeys ein. Verschluesselte Anwendungsdaten
   werden als Signal-PreKey- beziehungsweise Whisper-Ciphertext uebertragen.
6. Der Relay leitet binaere Frames weiter, ohne die Client-Nutzdaten
   zu entschluesseln. TTL oder manueller Close entfernt den Kanalzustand.

Das Join-Secret ist ausschliesslich ein Bearer-Geheimnis fuer den
Relay-Kanalzugriff und kein Schluessel zur Nachrichtenverschluesselung.
Der separate X25519/ML-KEM-1024-Hybrid-KEM-Baustein im Rust-Core ist
nicht das Handshake-Protokoll des Flutter-Live-Chats. Netzwerk- und
Verbindungsmetadaten bleiben fuer den Relay und die Infrastruktur sichtbar.

## Datenhaltung

- Vault-Dateien: `shadow_vault.bin` und `shadow_auth.meta` im App-Support-
  Verzeichnis oder konfigurierten Testverzeichnis.
- Kontakte: im Real-Modus `contacts.enc`; der Test-/Entwicklungspfad kann
  `contacts.json` verwenden, wenn kein PIN bereitgestellt ist.
- Relay-Kanaele, Relay-Metriken und Frames: Arbeitsspeicher des Prozesses.
- Identitaets-Seed: iOS Keychain bzw. Android Keystore-verschluesselter
  Eintrag in privaten App-Praeferenzen.

Details zu Schluesselmaterial und Risiken:
[Kryptografie-Spezifikation](CRYPTO_SPEC.md),
[Datenschutz](PRIVACY.md) und [Threat Model](THREAT_MODEL.md).
