#!/usr/bin/env bash
# Install the debug APK (make tv-apk) on the emulator and launch it from the leanback launcher. Idempotent.
set -euo pipefail
cd "$(dirname "$0")/../.."
export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
export PATH="$ANDROID_HOME/platform-tools:$PATH"
echo "tv-install: dev.tvcast.tv"
exec python3 -m tools.emulator install "$@"
