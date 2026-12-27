# ADR 0001: Store-and-Forward-Relay vor produktivem Mixnet

- **Status:** Proposed / Active Baseline
- **Kontext:** Mobile Messenger benötigen berechenbare Latenz, Push-/Wake-up-Verhalten und Akkulaufzeit. Ein vollwertiges Mixnet erhöht Jitter, Retries und Knotenabhängigkeiten erheblich.
- **Entscheidung:** `shadowspeak` deklariert den aktuellen Transportpfad explizit als gehärtetes Relay mit End-to-End-Krypto im Core – **nicht** als Mixnet. Eine Mixnet-Integration wird erst nach separatem Latency-/Battery-Budget und Multihop-Failure-Tests in einen eigenen Pfad gezogen.
- **Konsequenzen:** Keine Mixnet-Claims in Docs/UI; Fokus auf Metadaten-Minimierung, saubere Fehlerpfade und CI-Gates.
