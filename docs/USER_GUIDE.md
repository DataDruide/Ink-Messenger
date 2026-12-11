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

Der Real-PIN oeffnet die Real-Ansicht. Der Fake-PIN loest den implementierten
Decoy-Pfad aus, der Dateien best-effort ueberschreibt und entfernt.
Dies ist keine Garantie gegen forensische Wiederherstellung und keine
nachgewiesene plausible Abstreitbarkeit. Die PIN-Metadaten und lokale
Speichergrenzen sind im [Threat Model](THREAT_MODEL.md) beschrieben.

## Chat-Invite

1. Im Real-Modus einen Kanal starten; der Client erstellt standardmaessig
   einen Kanal mit 30 Sekunden TTL.
2. Das Invite kopieren und dem zweiten Testgeraet uebermitteln.
3. Das zweite Geraet muss denselben Relay erreichen und kann das Invite
   innerhalb der TTL verwenden.
4. Das Invite enthaelt ein Join-Secret. Wer es erhaelt, kann dem Kanal
   beitreten. Die App plant die Zwischenablage nach 30 Sekunden zu leeren;
   diese Bereinigung ist best-effort.

Der aktuelle Live-Chat verwendet keinen integrierten Hybrid-Handshake. Die
angezeigten Kontakt-Fingerprints oder Signaturen sind keine automatische
Authentisierung des spaeteren Relay-Chats. Siehe
[Kryptografie-Spezifikation](CRYPTO_SPEC.md).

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
