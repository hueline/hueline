#!/usr/bin/env bash
# Checks what Hueline remembers and the "Launch at login" switch, using a store
# in memory and a stand-in login item: the user's own settings and login items
# are never touched. Builds a small command-line tool from the app's own code
# into ./build.
# Usage: scripts/check-settings.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
mkdir -p build/settings-check

swiftc -swift-version 6 \
  Hueline/Overlay/OverlayStyle.swift \
  Hueline/Overlay/MenuBarTextColor.swift \
  Hueline/Themes/Theme.swift \
  Hueline/Themes/OpacityLevel.swift \
  Hueline/Settings/SettingsStore.swift \
  Hueline/Settings/LaunchAtLogin.swift \
  scripts/SettingsCheck/main.swift \
  -o build/settings-check/settings-check

build/settings-check/settings-check
