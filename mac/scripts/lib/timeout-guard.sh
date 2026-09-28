#!/usr/bin/env bash
# Shared by mac/scripts/muter-test.sh and mac/scripts/mutation-mac.sh.
#
# macOS ships no `timeout` binary and this project has no Homebrew
# coreutils dependency, so a hard wall-clock timeout is implemented with
# a background watchdog plus bash job control instead. The caller must
# `set -m` before sourcing this so the backgrounded command gets its own
# process group -- otherwise only the top-level process would be killed,
# leaving any child processes it spawned still running.

# Runs "$@" with a hard wall-clock timeout, killing the whole process
# group on expiry. Exit status: the command's own status if it finished
# in time, or a non-zero status (from SIGKILL) if it was timed out.
run_with_timeout() {
    local timeout_seconds="$1"
    shift

    "$@" &
    local child=$!

    (
        # Run each sleep in the background and wait on it, with a trap that
        # kills it: killing only this subshell would orphan the `sleep`,
        # which keeps the caller's stdout pipe open for the full timeout.
        local_sleep=""
        trap '[[ -n "${local_sleep}" ]] && kill "${local_sleep}" 2>/dev/null; exit 0' TERM
        sleep "${timeout_seconds}" &
        local_sleep=$!
        wait "${local_sleep}"
        if kill -0 "${child}" 2>/dev/null; then
            echo "timeout-guard: TIMEOUT after ${timeout_seconds}s, killing process group ${child}" >&2
            kill -TERM -"${child}" 2>/dev/null || kill -TERM "${child}" 2>/dev/null || true
            sleep 5 &
            local_sleep=$!
            wait "${local_sleep}"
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
