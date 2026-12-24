#!/bin/bash
set -euo pipefail

UDID="${IOS_SIMULATOR_UDID:-5300B914-13BC-4BEB-98CC-61A231111E11}"

if ! xcrun simctl list devices | grep -q "$UDID"; then
  echo "iOS-Simulator nicht gefunden: $UDID"
  exit 1
fi

payload="$(xcrun simctl pbpaste "$UDID")"

if [[ -z "$payload" ]]; then
  echo "iOS-Zwischenablage ist leer."
  exit 1
fi

if ! printf '%s' "$payload" | python3 -c '
import json, sys
data = json.load(sys.stdin)
if not isinstance(data, dict) or data.get("v") != 2:
    raise SystemExit(1)
'; then
  echo "Kein gültiger ShadowSpeak-Einladungscode (JSON v2)."
  exit 1
fi

printf '%s' "$payload" | pbcopy
echo "ShadowSpeak-Code vom iOS-Simulator auf Mac übertragen."
echo "Jetzt auf Android: Kontakt hinzufügen → Aus Zwischenablage einfügen."
