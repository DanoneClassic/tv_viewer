#!/bin/bash
# Packs build/TVCast.app into build/TVCast-<version>.dmg (drag-to-Applications layout).
# Run `make mac-app` first; `make mac-dmg` does both.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
VERSION="${VERSION:-1.0.0}"
APP_DIR="$ROOT/build/TVCast.app"
DMG_NAME="$(cd "$ROOT" && python3 -m tools.packaging dmg-name "$VERSION")"
DMG="$ROOT/build/$DMG_NAME"
STAGE="$ROOT/build/dmg-stage"

test -d "$APP_DIR" || { echo "missing $APP_DIR; run make mac-app first" >&2; exit 2; }
codesign --verify --strict "$APP_DIR"

echo "Staging $STAGE"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP_DIR" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "TV Cast" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
hdiutil verify "$DMG"

echo "✓ $DMG"
