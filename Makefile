# TV Cast — single entry point for tests and quality gates. See CLAUDE.md.
SHELL := /bin/bash
export JAVA_HOME ?= /opt/homebrew/opt/openjdk@17
export ANDROID_HOME ?= /opt/homebrew/share/android-commandlinetools
export PATH := $(ANDROID_HOME)/platform-tools:$(ANDROID_HOME)/emulator:$(JAVA_HOME)/bin:$(PATH)

PY      := python3
GRADLE  := cd tv && ./gradlew --console=plain
SWIFT   := cd mac && swift
# Quiet wrappers: full output goes to reports/<name>.log, stdout gets one PASS/FAIL line.
QUIET   := $(PY) -m tools.quiet
GRADLE_Q := tv/gradlew -p tv --quiet --console=plain
MODULE  ?=
FILES   ?=
CLASSES ?=
BASE    ?= main
CHANGED_OUT ?= reports/changed.json

.PHONY: test test-mac test-tv test-tools arch crap crap-mac crap-tv mutation mutation-mac mutation-tv gate gate-changed \
        tasks tasks-check next brief verdict merge-task mac-app mac-dmg tv-apk tv-release release emu-up emu-link tv-install interop measure-mac

## ---------- tests ----------
test: test-tools test-mac test-tv

test-tools:
	@$(QUIET) --name test-tools --parser pytest -- $(PY) -m pytest -q tools

test-mac:
	@if [ -f mac/Package.swift ]; then $(QUIET) --name test-mac --parser swift -- swift test -q --package-path mac --enable-code-coverage --skip CastInteropTests --skip CastMeasurementTests; else echo "mac/: no package yet"; fi

test-tv:
	@if [ -x tv/gradlew ]; then $(QUIET) --name test-tv --parser gradle --junit-glob 'tv/*/build/test-results/test/*.xml' -- $(GRADLE_Q) test; else echo "tv/: no gradle project yet"; fi

## ---------- plan (docs/tasks.yaml, briefs) ----------
tasks:
	$(PY) -m tools.plan sync

tasks-check:
	$(PY) -m tools.plan check

next:
	@$(PY) -m tools.plan next

brief:
	@test -n "$(ID)" || { echo "usage: make brief ID=T1.2"; exit 2; }
	$(PY) -m tools.plan brief $(ID)

## ---------- architecture ----------
arch:
	$(PY) -m tools.archlint --config tools/archlint/layers.toml --root .

## ---------- CRAP ----------
crap: crap-mac crap-tv

crap-mac:
	@if [ -f mac/Package.swift ]; then \
	  $(QUIET) --name crap-mac-test --parser swift -- swift test -q --package-path mac --enable-code-coverage --skip CastInteropTests --skip CastMeasurementTests && \
	  $(PY) -m tools.crap swift --package mac --out reports/crap/mac ; \
	else echo "mac/: skip"; fi

crap-tv:
	@if [ -x tv/gradlew ]; then \
	  $(QUIET) --name crap-tv-test --parser gradle -- $(GRADLE_Q) test jacocoTestReport && \
	  $(PY) -m tools.crap kotlin --jacoco-glob 'tv/*/build/reports/jacoco/test/jacocoTestReport.xml' --out reports/crap/tv ; \
	else echo "tv/: skip"; fi

## ---------- mutation ----------
mutation: mutation-mac mutation-tv

mutation-mac:
	@if [ -f mac/muter.conf.yml ]; then \
	  mkdir -p reports/mutation/mac && \
	  (cd mac && MODULE=$(MODULE)$(if $(FILES), FILES='$(FILES)') scripts/mutation-mac.sh > ../reports/mutation/mac/run.log 2>&1); rc=$$?; \
	  grep -E '^(mutation-mac|timeout-guard):' reports/mutation/mac/run.log; \
	  $(PY) -m tools.quiet.mutation --format muter reports/mutation/mac/report.txt; exit $$rc; \
	else echo "mac/: muter not configured yet"; fi

mutation-tv:
	@if [ -x tv/gradlew ]; then \
	  $(QUIET) --name mutation-tv --parser gradle -- $(GRADLE_Q) $(if $(MODULE),:$(MODULE):pitest,pitest) $(if $(CLASSES),-PpitTargetClasses='$(CLASSES)'); rc=$$?; \
	  $(PY) -m tools.quiet.mutation --format pit 'tv/*/build/reports/pitest/mutations.xml' 'tv/*/build/reports/pitest/*/mutations.xml'; exit $$rc; \
	else echo "tv/: skip"; fi

## ---------- all gates ----------
gate: test arch crap mutation
	@echo "✅ gate passed"

## Fast incremental pre-check (git diff vs merge-base of BASE): tests for changed units + dependents,
## arch, CRAP on changed functions, mutation only for changed files/classes. Not a merge check.
gate-changed:
	@BASE=$(BASE) CHANGED_OUT=$(CHANGED_OUT) tools/gate-changed.sh

## Deterministic APPROVE/REJECT verdict JSON (reports/gate/verdict.json); runs the gates itself, does not replace `gate`.
verdict:
	$(PY) -m tools.gate --run

merge-task:
	@test -n "$(BRANCH)" || { echo "usage: make merge-task BRANCH=feature/T1.2-task-name"; exit 2; }
	tools/merge-task.sh "$(BRANCH)"

## ---------- build / run ----------
mac-app:
	mac/scripts/bundle.sh

## VERSION=x.y.z stamps the app and names the dmg. Needs macOS (swift, codesign, hdiutil).
mac-dmg: mac-app
	mac/scripts/dmg.sh

tv-apk:
	$(GRADLE) :app:assembleDebug

## Release APK: signed with TVCAST_KEYSTORE* env vars (see README), debug-signed when unset.
tv-release:
	$(GRADLE) :app:assembleRelease
	@ls -1 tv/app/build/outputs/apk/release/*.apk

## Both installers for one version, collected in dist/ (git-ignored).
VERSION ?= 1.0.0
release: export VERSION := $(VERSION)
release: mac-dmg tv-release
	@mkdir -p dist
	cp build/TVCast-$(VERSION).dmg dist/
	cp tv/app/build/outputs/apk/release/app-release.apk dist/TVCast-tv-$(VERSION).apk
	@ls -1 dist/*$(VERSION)*

emu-up:
	tools/emulator/emu-up.sh

emu-link:
	tools/emulator/emu-link.sh

tv-install:
	tools/emulator/tv-install.sh

## Needs a JVM and the Mac keychain; the interop tests are skipped from `make test` (they fail without the CLI).
interop:
	tools/interop/run.sh

## Hardware encoder measurements (VideoToolbox); they report sizes and are skipped from `make test`.
measure-mac:
	swift test --package-path mac --filter CastMeasurementTests
