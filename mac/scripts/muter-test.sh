#!/usr/bin/env bash
# Test-runner executable for Muter (see mac/muter.conf.yml).
#
# Muter copies mac/ to a sibling mac_mutated/ and spawns this script with cwd
# set to that copy and an almost EMPTY environment (no PATH). It expects a
# POSIX exit code: 0 means "tests passed" (the mutant survived), non-zero
# means "tests failed" (the mutant was killed).
#
# How Muter 16 applies mutants (mutation schemata): it rewrites mac_mutated
# ONCE with every mutant guarded by
#     if ProcessInfo.processInfo.environment["<File>_<line>_<col>_<offset>"] != nil
# and then calls this script once for the baseline and once per mutant,
# with only that mutant's variable set. The sources never change between
# calls, so:
#
#   * The first call compiles everything (cold, slow); every later call is a
#     no-op incremental build that reuses the same binary. That binary
#     contains all mutants, so reusing it is correct -- there is nothing
#     stale to rebuild. (An earlier version touched every source file before
#     each call; that forced a full rebuild per mutant and exhausted the
#     mutation budget before a single mutant was reported.)
#   * The build and the tests run under separate timeouts: the cold build
#     may legitimately take minutes, while a test run that exceeds its
#     timeout is a mutant that broke a loop and must be cut off (counted as
#     killed by Muter, since the exit code is non-zero).
#
# macOS has no `timeout` binary, see lib/timeout-guard.sh.
set -euo pipefail
set -m # job control: each command gets its own process group, so a timeout
       # kills the whole tree (swift test spawns a test-runner helper).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/timeout-guard.sh
source "${SCRIPT_DIR}/lib/timeout-guard.sh"

export PATH="${MUTER_TEST_PATH:-/usr/bin:/bin:/usr/sbin:/sbin}"

SCRATCH_PATH="${MUTER_TEST_SCRATCH_PATH:-.build-muter}"
BUILD_TIMEOUT_SECONDS="${MUTER_TEST_BUILD_TIMEOUT:-1800}"
TIMEOUT_SECONDS="${MUTER_TEST_TIMEOUT:-120}"
# Overridable so tests can exercise the timeout logic without a real build.
BUILD_COMMAND="${MUTER_TEST_BUILD_COMMAND:-/usr/bin/swift build --build-tests --scratch-path ${SCRATCH_PATH}}"
TEST_COMMAND="${MUTER_TEST_COMMAND:-/usr/bin/swift test --skip-build --skip CastInteropTests --skip CastMeasurementTests --scratch-path ${SCRATCH_PATH}}"

NOT_APPLIED_FILE="${MUTER_TEST_NOT_APPLIED_FILE:-../reports/mutation/mac/not-applied.txt}"

# Prints the id of the mutant Muter activated for this run (a variable named
# <File>_<line>_<column>_<offset>), or nothing for the baseline run.
active_mutant() {
    env | grep -E '^[A-Za-z_][A-Za-z0-9_]*_[0-9]+_[0-9]+_[0-9]+=YES$' | head -n 1 | cut -d= -f1 || true
}

# Muter 16 lists some mutants -- e.g. a comparison in a closure whose
# statement also carries a RemoveSideEffects mutant -- without ever writing
# their schema into the sources. Running tests for one would test unmodified
# code and report a false "survived", so the run is skipped and recorded for
# tools/muterwrap/summary.py, which takes these out of the score. Exit 0
# rather than non-zero: without a test failure in the log Muter counts a
# non-zero exit as a build error and aborts after five in a row.
skip_if_not_applied() {
    local mutant="$1"
    [[ -z "${mutant}" ]] && return 1
    grep -rqF "environment[\"${mutant}\"]" Sources 2>/dev/null && return 1
    echo "muter-test: mutant ${mutant} is not in the sources (Muter dropped its schema); recorded as not applied"
    mkdir -p "$(dirname "${NOT_APPLIED_FILE}")"
    echo "${mutant}" >> "${NOT_APPLIED_FILE}"
}

main() {
    if skip_if_not_applied "$(active_mutant)"; then
        return 0
    fi
    # shellcheck disable=SC2086
    run_with_timeout "${BUILD_TIMEOUT_SECONDS}" ${BUILD_COMMAND}
    # shellcheck disable=SC2086
    run_with_timeout "${TIMEOUT_SECONDS}" ${TEST_COMMAND}
}

# Allow the pytest regression tests to `source` this file and call
# run_with_timeout directly without running main.
if [[ "${MUTER_TEST_SCRIPT_SOURCED:-0}" != "1" ]]; then
    main "$@"
fi
