#!/usr/bin/env bash
# Incremental gate: checks only what changed since merge-base(BASE, HEAD).
# Tests: changed units + their dependents. Mutation: changed units/files/classes only.
# Env: BASE (default main), DRY_RUN=1 (print commands only), CHANGED_PATHS (override git diff, for tests).
# `make gate` stays the full merge check; this is a fast pre-check while developing.
set -euo pipefail
cd "$(dirname "$0")/.."

BASE="${BASE:-main}"
OUT="${CHANGED_OUT:-reports/changed.json}"
FAILED=0

changed() {
  if [ -n "${CHANGED_PATHS+x}" ]; then
    # shellcheck disable=SC2086
    python3 -m tools.changed --out "$OUT" --paths $CHANGED_PATHS --field "$1"
  else
    python3 -m tools.changed --out "$OUT" --base "$BASE" --field "$1"
  fi
}

step() {
  echo "+ $*"
  if [ "${DRY_RUN:-}" = 1 ]; then return 0; fi
  "$@" || FAILED=1
}

has_plugin() { grep -q "$2" "tv/$1/build.gradle.kts" 2>/dev/null; }

if [ "$(changed everything)" = 1 ]; then
  echo "gate-changed: build definition, tooling or specs changed -> full gate"
  step make gate
  exit "$FAILED"
fi

SWIFT_TESTS="$(changed swift_tests)"
SWIFT_FILES="$(changed swift_files)"
GRADLE_TESTS="$(changed gradle_tests)"
GRADLE_MUTATION="$(changed gradle_mutation)"
CLASSES="$(changed kotlin_classes | tr ' ' ',')"
echo "gate-changed: swift tests [${SWIFT_TESTS}] gradle tests [${GRADLE_TESTS}] (base ${BASE})"

if [ -n "$SWIFT_TESTS" ]; then
  FILTERS=()
  for target in $SWIFT_TESTS; do FILTERS+=(--filter "$target"); done
  step python3 -m tools.quiet --name changed-test-mac --parser swift -- \
    swift test -q --package-path mac --enable-code-coverage "${FILTERS[@]}"
fi

if [ -n "$GRADLE_TESTS" ]; then
  TASKS=()
  for module in $GRADLE_TESTS; do
    TASKS+=(":$module:test")
    if has_plugin "$module" jacoco; then TASKS+=(":$module:jacocoTestReport"); fi
  done
  step python3 -m tools.quiet --name changed-test-tv --parser gradle --junit-glob 'tv/*/build/test-results/test/*.xml' -- \
    tv/gradlew -p tv --quiet --console=plain "${TASKS[@]}"
fi

step make arch

# Only changed functions are gated (<= 15); --max is lifted because a filtered run leaves
# unrelated code uncovered and the full `make crap` remains the check for the rest.
if [ -n "$SWIFT_TESTS" ]; then
  step python3 -m tools.crap swift --package mac --out reports/crap/mac --changed-since "$BASE" --max 1000000
fi
if [ -n "$GRADLE_TESTS" ]; then
  step python3 -m tools.crap kotlin --jacoco-glob 'tv/*/build/reports/jacoco/test/jacocoTestReport.xml' \
    --out reports/crap/tv --changed-since "$BASE" --max 1000000
fi

if [ -n "$SWIFT_FILES" ]; then
  MUTATE=""
  for file in $SWIFT_FILES; do MUTATE="$MUTATE ${file#mac/}"; done
  step make mutation-mac "FILES=${MUTATE# }"
fi
if [ -n "$CLASSES" ]; then
  for module in $GRADLE_MUTATION; do
    if has_plugin "$module" pitest; then step make mutation-tv "MODULE=$module" "CLASSES=$CLASSES"; fi
  done
fi

if [ "$FAILED" = 0 ]; then echo "gate-changed passed"; else echo "gate-changed FAILED"; fi
exit "$FAILED"
