#!/usr/bin/env bash
# Checks the built-in themes: every file decodes, every color of every style
# meets the worst-case contrast minimum at every stop of the opacity slider, and broken files are rejected.
# Builds a small command-line tool from the app's own theme model into ./build.
# Usage: scripts/check-themes.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
mkdir -p build/theme-check

swiftc -swift-version 6 -O \
  Hueline/Overlay/OverlayStyle.swift \
  Hueline/Overlay/MenuBarTextColor.swift \
  Hueline/Themes/Theme.swift \
  Hueline/Themes/OpacityLevel.swift \
  Hueline/Themes/ThemeContrast.swift \
  Hueline/Themes/ThemeLibrary.swift \
  scripts/ThemeCheck/main.swift \
  -o build/theme-check/theme-check

build/theme-check/theme-check Hueline/Themes/BuiltIn build/theme-check/broken
