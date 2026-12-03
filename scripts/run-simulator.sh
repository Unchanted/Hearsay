#!/bin/bash
# Builds Hearsay and launches it in the iOS Simulator.
# Usage: scripts/run-simulator.sh ["iPhone 17 Pro"]
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE="${1:-}"
if [ -z "$DEVICE" ]; then
  # Pick the first available iPhone simulator.
  DEVICE=$(xcrun simctl list devices available | grep -m1 -oE "iPhone [^(]+" | sed 's/ *$//')
fi
echo "Using simulator: $DEVICE"

command -v xcodegen >/dev/null && xcodegen generate --quiet

xcodebuild -project Hearsay.xcodeproj -scheme Hearsay \
  -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build | tail -n 5

xcrun simctl boot "$DEVICE" 2>/dev/null || true
open -a Simulator
xcrun simctl install "$DEVICE" build/Build/Products/Debug-iphonesimulator/Hearsay.app
xcrun simctl launch "$DEVICE" com.omdwivedi.Hearsay
