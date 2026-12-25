#!/usr/bin/env bash
# Generate the Xcode project, build Hueline (Debug) into ./build and launch it.
# Usage: scripts/run.sh [Debug|Release]
set -euo pipefail

CONFIGURATION="${1:-Debug}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "==> Generating Xcode project"
xcodegen generate --quiet

echo "==> Building ($CONFIGURATION)"
xcodebuild \
  -project Hueline.xcodeproj \
  -scheme Hueline \
  -configuration "$CONFIGURATION" \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath "$ROOT/build" \
  -packageCachePath "$ROOT/build/PackageCache" \
  -quiet \
  build

APP="build/Build/Products/$CONFIGURATION/Hueline.app"

echo "==> Restarting Hueline"
pkill -x Hueline 2>/dev/null || true
sleep 0.5
open "$APP"
echo "==> Running: $APP"
