#!/usr/bin/env bash
# Mac <-> TV interop: builds and starts tv/receiver-cli (a fake TV on loopback), runs the Mac
# interop tests against it, and always stops the CLI again (normal exit, failure, Ctrl-C, SIGTERM).
#
# Handshake with the tests: the CLI prints `READY port=N` on stdout; the PIN is fixed with the
# CLI's test-only --pin flag. Both reach the tests as TVCAST_INTEROP_PORT / TVCAST_INTEROP_PIN.
# Env: TVCAST_INTEROP_PIN (default: random 4 digits), INTEROP_TEST_CMD (default: the Mac interop
# tests; overridable so tests/test_run.py can exercise the script alone).
set -uo pipefail
cd "$(dirname "$0")/../.."

export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
CLI=tv/receiver-cli/build/install/receiver-cli/bin/receiver-cli
READY_TIMEOUT_S=30
STOP_TIMEOUT_S=5

PIN="${TVCAST_INTEROP_PIN:-$(printf '%04d' $((RANDOM % 10000)))}"
LOG="$(mktemp -t tvcast-interop-cli)"
CLI_PID=""

stop_cli() {
  [ -n "$CLI_PID" ] || return 0
  kill "$CLI_PID" 2>/dev/null
  for _ in $(seq $((STOP_TIMEOUT_S * 10))); do
    kill -0 "$CLI_PID" 2>/dev/null || break
    sleep 0.1
  done
  kill -9 "$CLI_PID" 2>/dev/null
  wait "$CLI_PID" 2>/dev/null
  CLI_PID=""
}

cleanup() {
  [ -n "${TEST_PID:-}" ] && kill "$TEST_PID" 2>/dev/null
  stop_cli
  rm -f "$LOG"
}
# The EXIT trap covers normal exit and `exit` from signal handlers.
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

tv/gradlew -p tv --quiet --console=plain :receiver-cli:installDist || { echo "interop: building receiver-cli failed" >&2; exit 1; }

# The start script ends in `exec java`, so $! is the JVM itself.
"$CLI" --pin "$PIN" > "$LOG" 2>&1 &
CLI_PID=$!

PORT=""
for _ in $(seq $((READY_TIMEOUT_S * 10))); do
  PORT="$(sed -n 's/^READY port=\([0-9][0-9]*\)$/\1/p' "$LOG")"
  [ -n "$PORT" ] && break
  kill -0 "$CLI_PID" 2>/dev/null || break
  sleep 0.1
done
if [ -z "$PORT" ]; then
  echo "interop: receiver-cli did not become ready:" >&2
  cat "$LOG" >&2
  exit 1
fi

export TVCAST_INTEROP_PORT="$PORT" TVCAST_INTEROP_PIN="$PIN"
# In the background plus `wait`, so a signal reaches the traps at once instead of after the tests.
bash -c "${INTEROP_TEST_CMD:-swift test -q --package-path mac --filter CastInteropTests}" &
TEST_PID=$!
wait "$TEST_PID"
STATUS=$?
exit "$STATUS"
