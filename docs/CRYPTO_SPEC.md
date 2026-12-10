# ShadowSpeak – Krypto-Spezifikation (v0.1)

## 1. Hybrid Key Encapsulation (`X25519` + `ML-KEM-1024`)
- Klassischer Diffie-Hellman-Anteil: `x25519-dalek` (`StaticSecret` / `PublicKey`, 32 Bytes).
- Post-Quantum-Anteil: `ml-kem` (`MlKem1024`, Encapsulation Key 1568 Bytes, Ciphertext 1568 Bytes, Shared Secret 32 Bytes).
- Kombination: `IKM = x25519_shared || ml_kem_shared` (64 Bytes), abgeleitet über `Hkdf::<Sha3_256>` mit Salt `b"shadowspeak-v0.1-hybrid-salt"` und Info `b"shadowspeak-v0.1-session-key"` zu einem 32-Byte-`SessionKey` (`Zeroize` + `ZeroizeOnDrop`).

## 2. Key-Rotation (`rotate_key`)
- Leitet aus dem aktuellen `SessionKey` über `Hkdf::<Sha3_256>` (Salt `b"shadowspeak-v0.1-ratchet"`, Info `b"next-chain-key"`) den nächsten 32-Byte-Schlüssel ab und nullt den vorherigen Zustand mit `zeroize`.

## 3. Authentifizierte Verschlüsselung (`ChaCha20-Poly1305`)
- 12-Byte-Zufalls-Nonce aus `OsRng`, vorangestellt vor Ciphertext + Poly1305-Tag (`nonce || ciphertext || tag`).
- Strikte Bindung von `aad` (z. B. `channel_id`); Abweichungen oder Manipulationen führen **Fail-Closed** zu `CryptoError::DecryptFailed`.

## 4. Lokaler Vault (`SecureVault`)
- PIN-Verifikation über `Argon2::default()` mit zufälligem Salt.
- Getrennte Prüfpfade für `real_pin` und `fake_pin`; `fake_pin` ruft `crypto_shred()` auf und liefert `UnlockOutcome::DecoyTriggered`.
- `crypto_shred()` überschreibt `shadow_vault.bin` und `shadow_auth.meta` mit Zufallsdaten (`OsRng`) und löscht die Dateien anschließend.
