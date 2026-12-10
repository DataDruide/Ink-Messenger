# ShadowSpeak – Threat Model (v0.1)

## Schutzziele
- **Vertraulichkeit & Post-Quantum-Resilienz:** Hybrider Schlüsselaustausch aus `X25519` und `ML-KEM-1024`, kombiniert über `HKDF-SHA3-256`, mit `ChaCha20-Poly1305`-AEAD und schrittweiser Schlüsselrotation (`rotate_key`).
- **Ephemeres Relay ohne Nutzdaten-Persistenz:** `shadowspeak-relay` hält Kanäle ausschließlich im RAM (`HashMap` unter `RwLock`), erzwingt harte TTLs mit Hintergrund-Sweeper und weist ungültige Secrets oder abgelaufene Kanäle strikt **Fail-Closed** ab.
- **Lokaler Vault & Zwangssituationen (Dual-PIN):** Real-PIN entsperrt den Vault, Fake-PIN löst unmittelbar `crypto_shred()` aus (Zufallsüberschreibung + Entfernen der Vault-Dateien) und wechselt in die `DecoyModeScreen`-Tarnansicht.
- **Inaktivitäts-Schutz:** `enforce_inactivity_kill` shreddet den Vault automatisch nach Überschreiten des konfigurierten Inaktivitäts-Schwellenwerts.

## Bewusste Grenzen & Restrisiken
- **Kompromittiertes Endgerät / OS:** Keylogger, Rootkits oder kompromittierte Betriebssystemkerne können Klartexte vor der Verschlüsselung oder nach der Entschlüsselung abgreifen.
- **Kein Ersatz für Transport-TLS in Produktivnetzen:** Im lokalen Prototyp- und Testbetrieb läuft das Relay auf `127.0.0.1`; für öffentliche Netze ist zwingend TLS (`wss://` / `https://`) davorzuschalten.
- **Kein ungesicherter Fehlalarm-Wipe:** Automatische Löschtrigger ohne klare Schwellenwerte bergen das Risiko versehentlichen Datenverlusts.
