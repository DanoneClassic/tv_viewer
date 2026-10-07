#!/usr/bin/env bash
# Create the AVD "tvcast_atv" if missing, boot it and wait for sys.boot_completed. Idempotent.
# Extra args pass through (e.g. --dry-run, --timeout 300).
set -euo pipefail
cd "$(dirname "$0")/../.."
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$JAVA_HOME/bin:$PATH"
echo "emu-up: AVD tvcast_atv (ANDROID_HOME=$ANDROID_HOME)"
exec python3 -m tools.emulator up "$@"
