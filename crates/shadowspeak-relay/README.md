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
Netzwerkschutzkonfiguration verwenden. Eine Self-Host-Vorlage mit Caddy,
automatischem TLS und privatem Relay-Backend liegt unter
[`deploy/relay`](../../deploy/relay/README.md).

## HTTP- und WebSocket-Schnittstellen

| Methode und Pfad | Verhalten |
|---|---|
| `POST /channels` | Erstellt Kanal; optionales JSON-Feld `ttl_seconds` |
| `POST /channels/:id/close` | Schliesst Kanal mit `x-shadow-secret` |
| `GET /ws/:id` | WebSocket-Join mit `x-shadow-secret` und Subprotocol `shadow-v1` |

Kanal-Erstellung ist nicht authentisiert. Ein Kanal hat standardmaessig
900 Sekunden TTL, begrenzt auf 5 bis 3600 Sekunden. Das Join-Secret ist ein
Bearer-Geheimnis und wird beim WebSocket-Join ueber den Header
`x-shadow-secret` uebermittelt. Das WebSocket-Subprotocol ist unabhaengig
davon `shadow-v1`. Bei `ws://`/`http://` wird das Secret nicht durch TLS
geschuetzt.

## Ressourcenlimits

- 1024 aktive Kanaele pro Prozess
- 8 aktive WebSocket-Verbindungen pro Kanal
- 64 KiB maximale Binaerframe-Groesse
- 256 Frames je 10-Sekunden-Fenster pro Kanal
- 10 angenommene Kanal-Erstellungen je Client-IP und Minute; maximal 4096
  gleichzeitig erfasste Client-IPs
- 1 KiB maximales HTTP-Request-Body-Limit
- Interne Broadcast-Queue mit Kapazitaet 128

Bei Ueberschreitung der Frame-/Verbindungslimits werden neue Verbindungen
oder Frames abgelehnt bzw. die Verbindung beendet. Die IP-Rate-Limitierung
ist pro Prozess und keine globale DDoS-Abwehr. Forwarded-IP-Header werden
nur ausgewertet, wenn `SHADOWSPEAK_RELAY_TRUST_PROXY=true` gesetzt ist; dann
muss der Relay ausschliesslich hinter einem vertrauenswuerdigen Proxy und
nicht direkt oeffentlich erreichbar sein.

## Betriebshinweise

Der Relay speichert Kanalzustand nicht auf Datentraegern. Host, Netzwerk,
Reverse-Proxy und Betriebssystem koennen dennoch Logs oder Metadaten
erzeugen. Die Self-Host-Vorlage konfiguriert einen TLS-Proxy, aber keine
Authentisierung fuer die Kanalerstellung und keine produktionsreife
Betriebsueberwachung.
Siehe [Threat Model](../../docs/THREAT_MODEL.md).
