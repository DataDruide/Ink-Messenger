# Vendor & Claim Policy

- **Nachweis vor Marketing:** Keine Zusicherungen im CREO-/Cyberbunker-Stil ohne prüfbare Invarianten oder Tests.
- **Transport-Transparenz:** Solange kein produktives Mixnet im Messaging-Pfad läuft, wird der Transport als gehärtetes Relay deklariert.

## Managed-Heap & Out-Buffer Boundaries
- **Immutable Dart-Strings:** Strings im Managed Heap lassen sich nicht deterministisch zeroizieren und können bis zur GC-Bereinigung verbleiben.
- **Zwischenkopien:** `Uint8List`-Slices und JSON-Decoder-Puffer sind Best-Effort-Zonen, kein Ersatz für native `zeroize`-Garantien.
- **Out-Buffer (`outPtr`):** Native Ausgabepuffer müssen größenbegrenzt bleiben, nach dem Kopieren sofort freigegeben werden und dürfen keine unkontrollierten Klartext-Kopien hinterlassen.
