#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="$ROOT_DIR/app/lib/services"
HELPER_FILE="$TARGET_DIR/ffi_zeroize.dart"

RAW_OUTSIDE=$(rg -n --glob '!ffi_zeroize.dart' '\b(calloc|malloc)\.free\s*\(' "$TARGET_DIR" || true)
if [[ -n "$RAW_OUTSIDE" ]]; then
  echo "FAIL: Raw calloc.free/malloc.free outside ffi_zeroize.dart:"
  echo "$RAW_OUTSIDE"
  exit 1
fi

if [[ ! -f "$HELPER_FILE" ]]; then
  echo "FAIL: Missing helper file $HELPER_FILE"
  exit 1
fi

HELPER_FREES=$(rg -n '\b(calloc|malloc)\.free\s*\(' "$HELPER_FILE" || true)
COUNT=$(printf '%s\n' "$HELPER_FREES" | sed '/^$/d' | wc -l | tr -d ' ')
if [[ "$COUNT" -lt 1 ]]; then
  echo "FAIL: Expected at least 1 free call in ffi_zeroize.dart, found $COUNT"
  exit 1
fi

# Prüfen, dass jeder zeroAndFreeNative*-Helper vor dem Free nullt/überschreibt
python3 - "$HELPER_FILE" <<'PY'
from __future__ import annotations

import re
import sys
from pathlib import Path

src = Path(sys.argv[1]).read_text(encoding="utf-8")
blocks = re.findall(
    r"void\s+(zeroAndFreeNative[A-Za-z0-9_]+)\s*\([^)]*\)\s*\{(.*?)\n\}",
    src,
    flags=re.DOTALL,
)
if not blocks:
    print("FAIL: No zeroAndFreeNative* helpers found in ffi_zeroize.dart", file=sys.stderr)
    sys.exit(1)

for name, body in blocks:
    has_free = re.search(r"\b(calloc|malloc)\.free\s*\(", body) is not None
    has_zero = any(token in body for token in ("fillRange(0,", ".value = 0", ".value = nullptr"))
    if not has_free or not has_zero:
        print(
            f"FAIL: Helper {name} violates zeroize-before-free invariant "
            f"(free={has_free}, zero={has_zero})",
            file=sys.stderr,
        )
        sys.exit(1)

print(f"OK: Verified {len(blocks)} zeroize-before-free helpers.")
PY

echo "OK: FFI memory hygiene invariant satisfied ($COUNT free calls in ffi_zeroize.dart)."
