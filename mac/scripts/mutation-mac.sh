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

cleanup() {
    echo "mutation-mac: cleaning up ../mac_mutated and muter_logs"
    rm -rf ../mac_mutated muter_logs
}
trap cleanup EXIT

build_command() {
    # --skip-update-check: the project is offline-only.
    local cmd="muter run --format plain --skip-update-check"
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
    # shellcheck disable=SC2086
    run_with_timeout "${BUDGET}" ${command} 2>&1 | tee "${REPORT_DIR}/report.txt" || status=$?

    # 137/143 = SIGKILL/SIGTERM from the watchdog.
    if [[ "${status}" -eq 137 || "${status}" -eq 143 ]]; then
        echo "mutation-mac: BUDGET EXCEEDED after ${BUDGET}s, run killed" >&2
    fi
    return "${status}"
}

main "$@"
