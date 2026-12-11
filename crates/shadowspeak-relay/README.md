# shadowspeak-relay

Axum-/Tokio-Relay fuer kurzlebige Kanaele. Kanalzustand und Frame-Queues
werden im Prozessspeicher gehalten; der Relay entschluesselt keine
Client-Frames.

## Start

```sh
cargo run -p shadowspeak-relay
```

Standard-Bind ist `127.0.0.1:8080`. Die Adresse kann ueber
`SHADOWSPEAK_RELAY_BIND` geaendert werden. Der Server implementiert kein
TLS; keine oeffentliche Bind-Adresse ohne vorgelagerte TLS- und
Netzwerkschutzkonfiguration verwenden.

## HTTP- und WebSocket-Schnittstellen

| Methode und Pfad | Verhalten |
|---|---|
| `POST /channels` | Erstellt Kanal; optionales JSON-Feld `ttl_seconds` |
| `POST /channels/:id/close` | Schliesst Kanal mit `x-shadow-secret` |
| `GET /ws/:id` | WebSocket-Join, Secret im Subprotocol `shadow-v1-<secret>` |

Kanal-Erstellung ist nicht authentisiert. Ein Kanal hat standardmaessig
900 Sekunden TTL, begrenzt auf 5 bis 3600 Sekunden. Das Join-Secret ist ein
Bearer-Geheimnis. Bei `ws://`/`http://` wird es nicht durch TLS geschuetzt.

## Ressourcenlimits

- 1024 aktive Kanaele pro Prozess
- 8 aktive WebSocket-Verbindungen pro Kanal
- 64 KiB maximale Binaerframe-Groesse
- 256 Frames je 10-Sekunden-Fenster pro Kanal
- Interne Broadcast-Queue mit Kapazitaet 128

Bei Ueberschreitung der Frame-/Verbindungslimits werden neue Verbindungen
oder Frames abgelehnt bzw. die Verbindung beendet. Limits verhindern nicht
jede Verfuegbarkeitsstoerung und sind keine globale Rate-Limitierung.

## Betriebshinweise

Der Relay speichert Kanalzustand nicht auf Datentraegern. Host, Netzwerk,
Reverse-Proxy und Betriebssystem koennen dennoch Logs oder Metadaten
erzeugen. Das Projekt konfiguriert keinen TLS-Proxy, keine Authentisierung
fuer die Kanalerstellung und keine produktionsreife Betriebsueberwachung.
Siehe [Threat Model](../../docs/THREAT_MODEL.md).
