#!/usr/bin/env bash
# Checks how tall the overlay is for the sizes of known displays: with a notch,
# with a camera cutout and without a camera. Needs no screen.
# Builds a small command-line tool from the app's own code into ./build.
# Usage: scripts/check-overlay-height.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
mkdir -p build/overlay-height-check

swiftc -swift-version 6 \
  Hueline/Overlay/OverlayHeight.swift \
  scripts/OverlayHeightCheck/main.swift \
  -o build/overlay-height-check/overlay-height-check

build/overlay-height-check/overlay-height-check
