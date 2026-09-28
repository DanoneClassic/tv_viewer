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

    # The watchdog waits with the `read -t` builtin on a never-written fifo
    # instead of forking `sleep`: with no child process it can never leave
    # an orphan holding the caller's stdout pipe, however early it is killed.
    local gate
    gate="$(mktemp -u "${TMPDIR:-/tmp}/timeout-guard.XXXXXX")"
    mkfifo "${gate}"
    # Opened (read-write, so it never blocks) and unlinked by the parent
    # before the fork, so there is no window where the watchdog can find it
    # missing and nothing is left on disk.
    exec 3<>"${gate}"
    rm -f "${gate}"
    (
        read -r -t "${timeout_seconds}" <&3 || true
        if kill -0 "${child}" 2>/dev/null; then
            echo "timeout-guard: TIMEOUT after ${timeout_seconds}s, killing process group ${child}" >&2
            kill -TERM -"${child}" 2>/dev/null || kill -TERM "${child}" 2>/dev/null || true
            read -r -t 5 <&3 || true
            kill -KILL -"${child}" 2>/dev/null || kill -KILL "${child}" 2>/dev/null || true
        fi
    ) &
    local watchdog=$!

    local status=0
    wait "${child}" || status=$?

    # The watchdog is no longer needed once the child is done. Kill its
    # whole process group (job control gives it its own) so nothing can
    # outlive it; fall back to the pid alone without job control.
    kill -KILL -"${watchdog}" 2>/dev/null || kill -KILL "${watchdog}" 2>/dev/null || true
    wait "${watchdog}" 2>/dev/null || true
    exec 3<&-

    return "${status}"
}
