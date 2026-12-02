#!/bin/bash
# Builds build/TVCast.app (LSUIElement menu bar app) from the SwiftPM executable and signs it.
#
# SIGN_IDENTITY (default "-" = ad-hoc). An ad-hoc signature changes with every build, so macOS
# asks for the Keychain item again after each rebuild. For a stable signature create a local
# self-signed "Code Signing" certificate in Keychain Access and run:
#   SIGN_IDENTITY="TV Cast Local" make mac-app
# VERSION (default 0.1.0) is stamped into CFBundleShortVersionString.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

echo "Building TVCast app $VERSION (sign: $SIGN_IDENTITY)..."
swift build -c release --package-path "$ROOT/mac"
BIN_PATH=$(swift build -c release --package-path "$ROOT/mac" --show-bin-path)

APP_DIR="$ROOT/build/TVCast.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_PATH/TVCastApp" "$APP_DIR/Contents/MacOS/TVCast"
# Localized strings (en is the development language; ru is the second)
cp -R "$ROOT/mac/Resources/"*.lproj "$APP_DIR/Contents/Resources/"
# Finder, the DMG window and the permission prompts show this icon (the menu bar keeps its SF Symbol).
cp "$ROOT/mac/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/"

PLIST="$APP_DIR/Contents/Info.plist"
cp "$ROOT/mac/Resources/Info.plist" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PLIST"

plutil -lint "$PLIST"
(cd "$ROOT" && python3 -m tools.packaging check-plist "$PLIST")

# No entitlements: the app is not sandboxed and not notarized. Screen Recording and Local Network
# are runtime (TCC) permissions granted by the user, not entitlements.
codesign --force --sign "$SIGN_IDENTITY" "$APP_DIR"
codesign --verify --strict "$APP_DIR"

echo "✓ TVCast.app built and signed at $APP_DIR"
