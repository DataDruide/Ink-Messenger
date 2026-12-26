# ShadowSpeak Prototyp: Bedienung

Diese Anleitung gilt fuer den aktuellen Entwicklungsstand. Die App ist kein
freigegebener sicherer Messenger; nur nicht-sensible Testdaten verwenden.

## Lokaler Start

1. Rust- und Flutter-Abhaengigkeiten gemaess
   [Entwicklungsanleitung](DEVELOPMENT.md) installieren.
2. Den Relay mit `cargo run -p shadowspeak-relay` starten.
3. Die App fuer den Simulator/Emulator bauen und starten. Im Android-Emulator
   verwendet sie `10.0.2.2:8080`; auf iOS-Simulator/macOS `127.0.0.1:8080`.
4. Ein Vault-Setup mit getrennten Real- und Fake-PINs durchlaufen.

## Real-Modus und Decoy

Der Real-PIN öffnet die Real-Ansicht. Der Fake-/Decoy-PIN löst ausschließlich
den Decoy-Pfad aus und öffnet den Tarnmodus. Er löscht weder den Vault noch
Kontakte, Gruppen, Identitäts-Seed oder Bildschirmschoner-Verifier.

Destruktive Löschung ist ein davon getrennter, ausdrücklich zu bestätigender
Panic-Wipe. Auch dieser bietet keine Garantie gegen forensische
Wiederherstellung oder plausible Abstreitbarkeit.

Die PIN-Metadaten und lokalen Speichergrenzen sind im
[Threat Model](THREAT_MODEL.md) beschrieben.

## Chat-Invite

1. Im Real-Modus einen Kanal starten. Die tatsächliche TTL richtet sich nach
   der Client- und Relay-Konfiguration.
2. Das Invite kopieren und dem zweiten Testgerät übermitteln.
3. Das zweite Gerät muss denselben Relay erreichen und das Invite innerhalb
   der Kanal-TTL verwenden.
4. Die App plant die Bereinigung der Zwischenablage nach dem Kopieren.
   Diese Bereinigung ist best-effort.

Das Invite enthält das Relay-Join-Secret sowie das öffentliche Signal-Bundle
und den dazugehörigen Signal-Identitätsschlüssel. Das Join-Secret dient nur
zum Beitritt am Relay; es ist nicht der Schlüssel für die
Nachrichtenverschlüsselung.

Die Sitzungseinrichtung verwendet libsignal mit Signal-PQXDH und
Kyber-Prekeys. Die Gegenstellenidentität wird mit dem im Invite enthaltenen
Signal-Schlüssel verglichen. Das ersetzt keine unabhängige Verifikation
einer realen Person oder eines Kontakts außerhalb des Invites.

Siehe [Kryptografie-Spezifikation](CRYPTO_SPEC.md).

## Kontakte

Kontakte gehoeren zum Real-Modus und werden beim Entsperren geladen. Im
normalen App-Pfad werden sie verschluesselt abgelegt. Testkonstruktoren ohne
Vault-PIN koennen Klartextdateien verwenden; diesen Pfad nicht mit echten
Kontakten betreiben.

## Relay- und Datenschutzgrenzen

Der Relay ist standardmaessig nur lokal erreichbar und bietet kein TLS.
Oeffentliche Netzwerke benoetigen zusaetzliche TLS- und Serverkonfiguration.
Auch dann bleiben Netzwerkmetadaten sichtbar. Detaillierte Informationen:
[Datenschutz](PRIVACY.md) und [Threat Model](THREAT_MODEL.md).
