#!/bin/bash
set -euo pipefail

# Resolve repo root from script location
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

echo "Building TVCast app..."
swift build -c release --package-path "$ROOT/mac"

# Get bin path
BIN_PATH=$(swift build -c release --package-path "$ROOT/mac" --show-bin-path)

# Create app bundle directories
APP_DIR="$ROOT/build/TVCast.app"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

# Copy binary
cp "$BIN_PATH/TVCastApp" "$APP_DIR/Contents/MacOS/TVCast"

# Localized strings (en is the development language; ru is the second)
cp -R "$ROOT/mac/Resources/"*.lproj "$APP_DIR/Contents/Resources/"

# Create Info.plist
cat > "$APP_DIR/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>ru</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>TVCast</string>
    <key>CFBundleIdentifier</key>
    <string>dev.tvcast.mac</string>
    <key>CFBundleName</key>
    <string>TV Cast</string>
    <key>CFBundleDisplayName</key>
    <string>TV Cast</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>TV Cast finds and connects to TVs on your local network.</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_tvcast._tcp</string>
    </array>
    <key>NSScreenCaptureUsageDescription</key>
    <string>TV Cast mirrors your screen to the TV.</string>
</dict>
</plist>
EOF

# Lint plist
plutil -lint "$APP_DIR/Contents/Info.plist"

# Codesign
codesign --force --sign - "$APP_DIR"

echo "✓ TVCast.app built and signed at $APP_DIR"
