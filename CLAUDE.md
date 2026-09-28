# TV Cast — CLAUDE.md

Screen mirroring **Mac → Android TV** over the local network. There is no internet, no cloud and no accounts.
It should feel like Sidecar or AirPlay: menu bar icon → pick a TV → the screen and sound are on the TV with minimal delay.

- `mac/` — the macOS menu bar app (Swift 6, SwiftUI, ScreenCaptureKit, VideoToolbox, Network.framework). SwiftPM package.
- `tv/` — the Android TV / Google TV receiver (Kotlin, Compose for TV, MediaCodec, AudioTrack). Gradle multi-module.
- `specs/` — **the source of truth shared by both sides**: Gherkin features and golden wire vectors (JSON).
- `docs/` — `architecture.md`, `protocol.md` (wire contract), `plan.md` (milestones and tasks), `adr/`.
- `tools/` — quality tooling in Python (CRAP calculator, `archlint` layer checker), with its own pytest tests.

Product decisions (fixed, do not re-litigate without an ADR):
- The TV platform is Android TV / Google TV (minSdk 28, target 35).
- Mirroring only (public ScreenCaptureKit API). There is **no** virtual/extended display (no private `CGVirtualDisplay`).
- Offline only: the apps must never open connections outside the LAN. No analytics or update checks.
- Design follows Apple's style: black and near-black surfaces, SF Symbols on the Mac, large calm typography, very few controls.

## Golden rule: tests matter more than code

1. **No production code without a failing test first.** Red → Green → Refactor in small steps (skill `tdd-cycle`).
2. A test describes **behaviour** at a public boundary, not implementation details. Tests must survive refactoring.
3. Never weaken, delete or `@Disabled`/`.disabled` a test to make a build pass. If a test is wrong, fix it in a separate `test:` commit and explain why.
4. The commit history must show the TDD order. For each behaviour, write a `test(scope): …` commit (red) **before** its `feat(scope): …` commit (green). A `refactor(scope): …` commit follows if needed.
5. Behaviour-level requirements start as Gherkin scenarios in `specs/features/` (skill `gherkin-specs`). Wire formats start as golden vectors in `specs/vectors/`. **Both platforms test against the same files.**

## Quality gates (all must pass before merging to `main`)

| Gate | Command | Threshold |
|---|---|---|
| Unit + integration tests | `make test` | 100 % green, no skipped tests |
| Architecture layers | `make arch` | 0 violations (skill `clean-architecture`) |
| CRAP | `make crap` | no function > **30**; new or changed functions ≤ **15** (skill `crap-reduction`) |
| Mutation score | `make mutation` | domain/protocol ≥ **85 %**; adapters/presentation ≥ **70 %** (skill `mutation-hardening`) |
| Everything | `make gate` | runs all of the above |

CRAP(m) = comp(m)² · (1 − cov(m))³ + comp(m). Here comp is cyclomatic complexity (lizard for Swift, JaCoCo for Kotlin) and cov is line coverage (0..1).
Mutation testing uses **PIT** for Kotlin (JVM modules) and **Muter** for Swift. Survivors are killed with behaviour tests or documented as equivalent in `reports/mutation/equivalent.md`.

## Architecture (skill `clean-architecture`)

Dependencies point inward only: `App → Presentation → Domain ← Infrastructure → Protocol`.
- **Domain**: entities, state machines, use cases and ports (protocols/interfaces). Pure language only: Foundation / kotlin stdlib. No I/O, no clocks, no randomness. Inject `Clock`, `RandomSource` and similar.
- **Protocol**: wire codecs, packetizer, reassembler, sequence arithmetic. Pure. It does not depend on Domain.
- **Infrastructure**: adapters for the ports (Network.framework, ScreenCaptureKit, VideoToolbox, Keychain / java.net sockets, NSD, MediaCodec, AudioTrack). Keep them thin: all decisions live in Domain or Protocol.
- **Presentation**: SwiftUI / Compose views plus ViewModels. ViewModels depend only on Domain and are unit-tested.
- **App**: the composition root. This is the only place where concrete adapters are wired.
Layer rules live in `tools/archlint/layers.toml` and are checked by `make arch`. SwiftPM targets and Gradle modules enforce the same boundaries at compile time.

## Layout

```
mac/Package.swift            targets: CastDomain, CastProtocol, CastInfrastructure, CastPresentation, TVCastApp (+ *Tests, TestSupport)
mac/scripts/bundle.sh        builds TVCast.app (LSUIElement menu bar app) from the SwiftPM executable
tv/                          modules: :domain :protocol :transport (pure JVM) · :platform :presentation :app (Android)
specs/features/*.feature     Gherkin, executed by Cucumber-JVM (tv) and by the Swift ExamplesTable loader (mac)
specs/vectors/*.json         golden wire vectors, executed by both sides
tools/crap, tools/archlint   Python quality tools (pytest)
reports/                     generated reports (git-ignored)
```

## Commands

```
make test          # mac: swift test · tv: ./gradlew test · tools: pytest
make test-mac | make test-tv | make test-tools
make arch          # layer rules for Swift + Kotlin
make crap          # CRAP report → reports/crap/, fails over the threshold
make mutation      # PIT + Muter → reports/mutation/
make gate          # test + arch + crap + mutation
make mac-app       # build TVCast.app into build/
make tv-apk        # assembleDebug
make emu-up        # boot the Android TV emulator (AVD "tvcast_atv")
make emu-link      # adb forward tcp control port + redirect udp media ports to the emulator
make tv-install    # install and launch on the emulator
```
Environment: `JAVA_HOME=/opt/homebrew/opt/openjdk@17`, `ANDROID_HOME=/opt/homebrew/share/android-commandlinetools`. The `Makefile` exports both.

## Git workflow (skill `git-workflow`)

- `main` is always green. Nobody commits directly to `main`, and a hook enforces this.
- One task = one branch: `feature/<task-id>-<slug>` (for example `feature/T1.2-media-header-codec`), `fix/…`, `chore/…`, `docs/…`.
- Use Conventional Commits: `test:`, `feat:`, `refactor:`, `fix:`, `docs:`, `chore:`, `build:`, with a scope (`mac-protocol`, `tv-domain`, …). A commit message is one short line, `type(scope): Name`, with no body and no trailers.
- Merge with `git merge --no-ff` only after `make gate` passes on the branch, then delete the branch.
- Checkpoints are annotated tags `cp-A`, `cp-B`, … created after emulator verification (skill `emulator-checkpoint`).
- Parallel subagents work in separate git worktrees on their own branches. The orchestrator merges.

## Multisession workflow (skills)

To avoid context pollution, TV Cast is managed through **Bionic skills** in separate sessions:
- **Orchestrator session** (`@tv-cast-orchestrator`) — reads `docs/plan.md`, picks the next ready task, decides agent and tier, then gives the user a ready-to-paste prompt for a new agent session.
- **Agent sessions** (`@tv-cast-mac-engineer`, `@tv-cast-tv-engineer`, `@tv-cast-tools-engineer`, `@tv-cast-spec-writer`) — each gets exactly one task on its own branch. The skill already contains the relevant parts of architecture, protocol, and quality-gate rules, so the agent does not need to load multiple files manually.
- **Quality-gate session** (`@tv-cast-quality-gate`) — runs after an agent reports "done", before any merge.
- **Emulator session** (`@tv-cast-emulator-tester`) — runs checkpoint scenarios (`cp-A` … `cp-D`) after a milestone is complete.

Workflow:
1. Open a session with `@tv-cast-orchestrator`. Ask "What is next?"
2. The orchestrator replies with a ready prompt. Open a **new** session, trigger the suggested skill, paste the prompt.
3. The agent works independently (red → green → refactor) and reports back.
4. Open a new session with `@tv-cast-quality-gate`, give it the branch name. Wait for `VERDICT: APPROVE`.
5. Return to the orchestrator session and ask to merge the branch.
6. Repeat.

See `.agents/runbook.md` for the full cheat-sheet.

## Agents (`.claude/agents/`)

| Agent | Role |
|---|---|
| `spec-writer` | Writes Gherkin features and golden vectors from `docs/`. It never writes production code. |
| `mac-engineer` | Implements Swift tasks with strict TDD. |
| `tv-engineer` | Implements Kotlin/Android tasks with strict TDD. |
| `tools-engineer` | Python quality tooling (CRAP, archlint, scripts) with TDD. |
| `quality-gate` | Independent reviewer. Checks TDD commit order, CRAP, mutation and layers, and kills surviving mutants. Its verdict is required before a merge. |
| `emulator-tester` | Runs the checkpoint scenarios on the Android TV emulator plus the Mac app, and records evidence. |

## Model routing (cost-aware delegation)

Every task in `docs/plan.md` has a tier. The orchestrator passes the matching `model` when it spawns the subagent. The agent's frontmatter holds its default, and the per-task override wins.

| tier | model | use for |
|---|---|---|
| **S** simple | `haiku` | scaffolding and config, boilerplate, localization strings, running scripts and checkpoints and collecting evidence, docs formatting, trivial pure functions with obvious tests |
| **M** medium | `sonnet` | typical TDD tasks: codecs, small state machines, ViewModels, UI screens, Python tooling, Gherkin specs, mutation hunting |
| **L** large | `opus` | real-time media (ScreenCaptureKit, VideoToolbox, MediaCodec, AudioTrack), concurrency and timing (reassembly, jitter buffer, heartbeat), session state machines, networking adapters, security and crypto, cross-platform interop bugs, any task that failed twice at a lower tier |

Escalation rules:
- If a subagent fails the gate twice, or reports that it is stuck, retry the task one tier up and pass along the failure notes.
- Architecture decisions, the protocol (`docs/protocol.md`) and ADRs are made by the orchestrator (the main session), not delegated to cheaper models.
- Reviews by `quality-gate` run on `sonnet`. They escalate to `opus` for tier-L tasks.

## Conventions

- Swift: Swift 6 strict concurrency, `swift-testing` (`@Test`, `#expect`) with parameterized tests. Types are `Sendable`. Use no singletons and no `static var` state.
- Kotlin: JUnit 5 + AssertJ, Cucumber-JVM for features, coroutines with `TestDispatcher` / virtual time. Use no `object` state holders.
- Name tests after behaviour: `receiverRequestsKeyframeWhenFrameIsLost`, not `testReassembler3`.
- Comments explain *why*. Keep code self-describing.
- The docs (`docs/protocol.md`) are updated **in the same branch** as any wire change, together with the vectors.

## Language

Code, identifiers, commits and docs are in English. UI strings are localized (ru and en). Talk to the user in Russian.
