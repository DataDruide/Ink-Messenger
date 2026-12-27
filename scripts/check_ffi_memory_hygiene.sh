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

if [[ -f "$HELPER_FILE" ]]; then
  HELPER_FREES=$(rg -n '\b(calloc|malloc)\.free\s*\(' "$HELPER_FILE" || true)
  COUNT=$(printf '%s\n' "$HELPER_FREES" | sed '/^$/d' | wc -l | tr -d ' ')
  if [[ "$COUNT" -ne 5 ]]; then
    echo "FAIL: Expected exactly 5 free calls in ffi_zeroize.dart, found $COUNT"
    exit 1
  fi
fi

echo "OK: FFI memory hygiene invariant satisfied."
