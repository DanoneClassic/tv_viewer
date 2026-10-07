#!/usr/bin/env bash
# adb forward tcp:47800 (control) and emulator redir udp:47801 (media) to the running emulator. Idempotent.
set -euo pipefail
cd "$(dirname "$0")/../.."
export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
echo "emu-link: tcp:47800 forward + udp:47801 redirect"
exec python3 -m tools.emulator link "$@"
