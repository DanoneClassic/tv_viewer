#!/usr/bin/env bash
# Test-runner executable for Muter (see mac/muter.conf.yml).
#
# Muter copies mac/ to a sibling mac_mutated/, applies one mutation to one
# source file, then spawns this script with cwd set to that copy and an
# EMPTY PATH. It expects a POSIX exit code: 0 means "tests passed" (the
# mutant survived), non-zero means "tests failed" (the mutant was killed).
#
# This script fixes two problems found running Muter on this project
# (see reports/mutation/equivalent.md, "T2.1"):
#
#   1. Stale incremental build: `swift build --scratch-path .build-muter`
#      sometimes treats the just-mutated file as unchanged and skips
#      recompiling it, so the mutant is tested against the *previous*
#      binary and is misreported as "survived". This happens because
#      SwiftPM's incremental build keys off each source file's mtime, and
#      Muter's in-place overwrite of the mutated file can land inside the
#      same one-second mtime bucket as the previous build's record.
#      Fix: force every source file's mtime strictly into the future
#      before building, so the incremental build can never consider it
#      unchanged (see force_recompile below).
#
#   2. No per-mutant timeout: a mutant that breaks a loop's termination
#      condition can hang `swift test` indefinitely (one run hung 33+
#      minutes). Fix: run the test command under a hard wall-clock
#      timeout and kill its whole process tree on expiry (see
#      run_with_timeout below). macOS has no `timeout` binary by
#      default, so this is implemented with a background watchdog and
#      bash job control (no coreutils dependency).
set -euo pipefail
set -m # job control: the test command gets its own process group, so we
       # can kill the whole tree (swift test spawns child test-runner
       # processes) instead of only the top-level `swift test` process.

export PATH="${MUTER_TEST_PATH:-/usr/bin:/bin:/usr/sbin:/sbin}"

SCRATCH_PATH="${MUTER_TEST_SCRATCH_PATH:-.build-muter}"
TIMEOUT_SECONDS="${MUTER_TEST_TIMEOUT:-120}"
SOURCE_DIRS="${MUTER_TEST_SOURCE_DIRS:-Sources Tests}"
# Overridable so tests can exercise the timeout/rebuild logic without
# invoking a real (slow) `swift test`.
TEST_COMMAND="${MUTER_TEST_COMMAND:-/usr/bin/swift test --scratch-path ${SCRATCH_PATH}}"

# Bumps every source file's mtime to a timestamp comfortably (60s) in the
# future, so a build system that only looks at "is this file newer than
# my last-seen record" can never mistake it for unchanged -- regardless
# of how close in wall-clock time the mutation write and the rebuild are.
force_recompile() {
    local dirs="$1"
    local future_epoch future_stamp
    future_epoch=$(( $(date +%s) + 60 ))
    future_stamp=$(date -r "${future_epoch}" +%Y%m%d%H%M.%S)
    # shellcheck disable=SC2086
    find ${dirs} -type f \( -name '*.swift' -o -name '*.h' -o -name '*.m' -o -name '*.c' \) \
        -exec touch -t "${future_stamp}" {} + 2>/dev/null || true
}

# Runs "$@" with a hard wall-clock timeout, killing the whole process
# group on expiry. Exit status: the command's own status if it finished
# in time, or a non-zero status (from SIGKILL) if it was timed out --
# either way Muter sees a failure and counts the mutant as killed.
run_with_timeout() {
    local timeout_seconds="$1"
    shift

    "$@" &
    local child=$!

    (
        sleep "${timeout_seconds}"
        if kill -0 "${child}" 2>/dev/null; then
            echo "muter-test.sh: TIMEOUT after ${timeout_seconds}s, killing process group ${child}" >&2
            kill -TERM -"${child}" 2>/dev/null || kill -TERM "${child}" 2>/dev/null || true
            sleep 5
            kill -KILL -"${child}" 2>/dev/null || kill -KILL "${child}" 2>/dev/null || true
        fi
    ) &
    local watchdog=$!

    local status=0
    wait "${child}" || status=$?

    # The watchdog is no longer needed once the child is done; silence
    # the "Terminated" job-control notice this can print.
    kill "${watchdog}" 2>/dev/null || true
    wait "${watchdog}" 2>/dev/null || true

    return "${status}"
}

main() {
    force_recompile "${SOURCE_DIRS}"
    # shellcheck disable=SC2086
    run_with_timeout "${TIMEOUT_SECONDS}" ${TEST_COMMAND}
}

# Allow the pytest regression tests to `source` this file and call
# force_recompile / run_with_timeout directly without running main.
if [[ "${MUTER_TEST_SCRIPT_SOURCED:-0}" != "1" ]]; then
    main "$@"
fi
