#!/bin/bash
# Renders the app icon set, menu bar glyphs and installer background into <output-directory>.
# Usage: render-brand.sh <output-directory>
set -euo pipefail

OUT="$1"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
TOOL_DIR="$(mktemp -d)"
trap 'rm -rf "$TOOL_DIR"' EXIT

mkdir -p "$OUT"
swiftc -O -o "$TOOL_DIR/render-brand" \
  "$REPO/branding/main.swift" "$REPO/Sources/GifwinkCore/BrandArt.swift"
"$TOOL_DIR/render-brand" "$OUT"
iconutil -c icns "$OUT/AppIcon.iconset" -o "$OUT/AppIcon.icns"
