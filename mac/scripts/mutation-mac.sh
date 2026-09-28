#!/usr/bin/env bash
# Entry point for `make mutation-mac`. Run from mac/ (the Makefile does).
#
# Wraps `muter run` with a hard wall-clock budget (a mutant that breaks a
# loop condition can otherwise hang the whole run for tens of minutes) and
# always removes Muter's scratch output (../mac_mutated, muter_logs) so a
# killed or failed run cannot poison the next one.
#
# Env: MODULE (limit mutation to Sources/<MODULE>), MUTATION_BUDGET
# (seconds, default 3600), MUTATION_MAC_COMMAND (override, used by tests).
set -euo pipefail
set -m # own process group for the run, see lib/timeout-guard.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/timeout-guard.sh
source "${SCRIPT_DIR}/lib/timeout-guard.sh"

BUDGET="${MUTATION_BUDGET:-3600}"
MODULE="${MODULE:-}"
REPORT_DIR="../reports/mutation/mac"

MUTATED_DIR="$(cd .. && pwd -P)/mac_mutated"
RM_ATTEMPTS=5

# Kills anything still running on the mutated copy -- e.g. a swift-frontend
# orphaned when its parent was killed -- so it cannot keep writing into the
# directory we are about to delete. Such processes carry absolute paths
# under mac_mutated in their command lines.
reap_strays() {
    local pids pid
    pids="$(pgrep -f "${MUTATED_DIR}" || true)"
    [[ -z "${pids}" ]] && return 0
    echo "mutation-mac: killing processes still using ${MUTATED_DIR}:" ${pids}
    for pid in ${pids}; do
        kill_tree "${pid}"
    done
}

# rm -rf can fail with "Directory not empty" while a dying build still
# flushes files, so retry a few times before giving up loudly.
remove_with_retry() {
    local attempt
    for (( attempt = 1; attempt <= RM_ATTEMPTS; attempt++ )); do
        rm -rf "$@" 2>/dev/null && return 0
        sleep 1
    done
    echo "mutation-mac: WARNING could not remove $* after ${RM_ATTEMPTS} attempts" >&2
    return 1
}

cleanup() {
    echo "mutation-mac: cleaning up ../mac_mutated and muter_logs"
    reap_strays
    remove_with_retry "${MUTATED_DIR}" muter_logs || true
}
trap cleanup EXIT

build_command() {
    # --skip-update-check: the project is offline-only.
    # --skip-coverage: Muter cannot read coverage through a custom executable.
    local cmd="muter run --format plain --skip-update-check --skip-coverage"
    if [[ -n "${MODULE}" ]]; then
        # Muter wants one --files-to-mutate flag per file.
        local file
        while IFS= read -r file; do
            cmd="${cmd} --files-to-mutate ${file}"
        done < <(find "Sources/${MODULE}" -name '*.swift' | sort)
    fi
    echo "${cmd}"
}

main() {
    local command="${MUTATION_MAC_COMMAND:-$(build_command)}"
    mkdir -p "${REPORT_DIR}"
    echo "mutation-mac: module=${MODULE:-all} budget=${BUDGET}s"
    echo "mutation-mac: running: ${command}"

    local status=0
    # Strays are reaped inside the pipeline too: an orphan that inherited
    # stdout would otherwise keep tee waiting for EOF forever.
    # shellcheck disable=SC2086
    {
        local run_status=0
        run_with_timeout "${BUDGET}" ${command} || run_status=$?
        reap_strays
        exit "${run_status}"
    } 2>&1 | tee "${REPORT_DIR}/report.txt" || status=$?

    # 137/143 = SIGKILL/SIGTERM from the watchdog.
    if [[ "${status}" -eq 137 || "${status}" -eq 143 ]]; then
        echo "mutation-mac: BUDGET EXCEEDED after ${BUDGET}s, run killed" >&2
    fi
    return "${status}"
}

main "$@"
