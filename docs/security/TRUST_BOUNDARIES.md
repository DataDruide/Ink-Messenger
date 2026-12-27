# Trust Boundaries

- **Native Core (`shadowspeak-core`):** Primitiven wie PQXDH, Ratchet und `zeroize` laufen nativ; Fehler an der FFI-Grenze dürfen keine ungenullten Puffer hinterlassen.
- **Dart FFI Services:** Alle Freigaben laufen über `app/lib/services/ffi_zeroize.dart` und werden durch `scripts/check_ffi_memory_hygiene.sh` geprüft.

## Managed-Heap & Out-Buffer Boundaries
- **Immutable Dart-Strings:** Strings im Managed Heap lassen sich nicht deterministisch zeroizieren und können bis zur GC-Bereinigung verbleiben.
- **Zwischenkopien:** `Uint8List`-Slices und JSON-Decoder-Puffer sind Best-Effort-Zonen, kein Ersatz für native `zeroize`-Garantien.
- **Out-Buffer (`outPtr`):** Native Ausgabepuffer müssen größenbegrenzt bleiben, nach dem Kopieren sofort freigegeben werden und dürfen keine unkontrollierten Klartext-Kopien hinterlassen.
