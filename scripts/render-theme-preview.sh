#!/usr/bin/env bash
# Renders every built-in theme, both variants, at menu bar size over four
# backgrounds into one PNG: build/theme-preview/themes.png
# Also writes build/theme-preview/themes-pattern.png: only the colorful
# background, all themes stacked, to compare them at a glance.
# Usage: scripts/render-theme-preview.sh [scale]   (default scale: 2)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
mkdir -p build/theme-preview

swiftc -swift-version 6 -O \
  Hueline/Overlay/OverlayStyle.swift \
  Hueline/Overlay/MenuBarTextColor.swift \
  Hueline/Themes/Theme.swift \
  Hueline/Themes/OpacityLevel.swift \
  Hueline/Themes/ThemeContrast.swift \
  Hueline/Themes/ThemeLibrary.swift \
  scripts/ThemePreview/main.swift \
  -o build/theme-preview/theme-preview

build/theme-preview/theme-preview Hueline/Themes/BuiltIn build/theme-preview/themes.png "${1:-2}"
