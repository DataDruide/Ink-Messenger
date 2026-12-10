#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "[1/3] Baue shadowspeak-core (FFI .dylib) und shadowspeak-relay..."
cargo build -p shadowspeak-core -p shadowspeak-relay

echo "[2/3] Starte RAM-Only Ephemeral Relay auf 127.0.0.1:8080..."
cargo run -p shadowspeak-relay &
RELAY_PID=$!

cleanup() {
  if kill -0 "$RELAY_PID" 2>/dev/null; then
    echo "Beende Relay (PID $RELAY_PID)..."
    kill "$RELAY_PID" 2>/dev/null || true
    wait "$RELAY_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

sleep 1

echo "[3/3] Starte Flutter-Client (macOS)..."
(cd app && flutter run -d macos)
