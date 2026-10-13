# Implementation plan

Each task is solved by **one subagent on its own branch** (`feature/<id>-<slug>`), in a separate worktree when tasks run in parallel. A task is done when `make gate` is green on the branch, the `quality-gate` agent approves it, and the orchestrator has merged it with `--no-ff`.

**Model routing:** `S` = simple → `haiku`, `M` = medium → `sonnet`, `L` = large or hard → `opus`. See "Model routing" in CLAUDE.md.
**Deps:** the task ids that must be merged first. Tasks with no mutual deps can run in parallel.

## M0 — Bootstrap

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T0.1 | Repo, CLAUDE.md, docs, agents, skills, hooks, Makefile skeleton | orchestrator | — | — |
| T0.2 | `tools/crap`: formula, lizard + llvm-cov (Swift) adapter, JaCoCo XML (Kotlin) adapter, report (md + json), thresholds, `--changed-only` from git diff | tools-engineer | M | T0.1 |
| T0.3 | `tools/archlint`: `layers.toml`, import scanner for `.swift` / `.kt`, module→layer mapping, violation report, exit code | tools-engineer | M | T0.1 |
| T0.4 | Mac skeleton: `Package.swift` with all targets and test targets, a smoke test per target, `bundle.sh` (Info.plist: LSUIElement, NSLocalNetworkUsageDescription, NSBonjourServices), Makefile targets | mac-engineer | S | T0.1 |
| T0.5 | TV skeleton: Gradle wrapper, version catalog, modules, JUnit5 + AssertJ, JaCoCo, PIT plugin (JVM modules), Cucumber on `:protocol` / `:domain`, Compose-for-TV hello screen, leanback manifest | tv-engineer | M | T0.1 |
| T0.6 | Swift test support: `ExamplesTable` (reads `Examples:` tables from `.feature`), `GoldenVectors` loader, Muter config + `make mutation-mac` | mac-engineer | M | T0.4 |
| T0.8 | Reliable Swift mutation runs: Muter sometimes reuses a stale incremental build, so a mutant is reported as surviving although the tests kill it (found in the T2.1 gate). Make each mutant rebuild deterministically (e.g. touch or clean the mutated target), and add a regression check with a known-killed mutant | tools-engineer | M | T0.6 |
| T0.7 | `make gate` wiring (test + arch + crap + mutation), `make emu-*` scripts, AVD creation | tools-engineer | S | T0.2–T0.6 |
| T0.9 | `tools/crap` change detection: match git-diff paths to JaCoCo/llvm-cov paths, real method line ranges, diff against merge-base (found in the T1.5 gate) | tools-engineer | M | T0.2 |
| T0.10 | Quiet make wrappers: full logs go to `reports/*.log`, stdout is one summary line (`PASS n` / `FAIL n: name: first error line`); `swift test -q`, gradle `--quiet --console=plain`; CRAP prints only functions over the threshold; mutation prints survivors as `file:line mutator` | tools-engineer | M | T0.7 |
| T0.11 | `tools/gate.py`: deterministic verdict JSON (`APPROVE`/`REJECT` + reasons) from test, arch, crap, mutation results; TDD order check from `git log` (`test:` before `feat:` per scope); Conventional Commit format check; scan diff for `@Disabled` / `.disabled` | tools-engineer | M | T0.10 |
| T0.12 | Incremental gate: `make gate-changed` maps `git diff` against merge-base to SwiftPM targets / Gradle modules, runs tests, Muter `--files-to-mutate` and PIT `targetClasses` only for them; full `make gate` stays the merge check | tools-engineer | M | T0.11 |
| T0.13 | Machine-readable plan: `docs/tasks.yaml` (id, tier, deps, status, agent, files, protocol sections) kept in sync with this table; `make next` prints the next ready task; `tools/brief.py <id>` writes `.agents/briefs/<id>.md` with the relevant `protocol.md` excerpts and a fixed ≤10-line report template | tools-engineer | M | T0.7 |
| T0.14 | Claude Code hooks in `.claude/settings.json`: PreToolUse blocks `--no-verify` and edits adding `@Disabled` / `.disabled`; PostToolUse runs `archlint` after Swift / Kotlin edits; SessionStart prints branch + task status in two lines; Stop refuses "done" while `make test` is red | tools-engineer | S | T0.11 |
| T0.15 | `tools/merge-task.sh <branch>`: run `gate.py`, on APPROVE `git merge --no-ff`, delete the branch, set `done` in `tasks.yaml`; refuses on REJECT | tools-engineer | S | T0.11, T0.13 |

## M1 — Wire protocol (both sides tested against the same vectors)

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T1.1 | Features + golden vectors: media header, control framing (partial reads, oversize), every control message, reassembly / loss / keyframe-limit / jitter-buffer scenarios with example tables | spec-writer | M | M0 |
| T1.2 | mac `CastProtocol`: `MediaPacketHeader` encode/decode, `ControlFrameCodec` (streaming decoder), `ControlMessage` JSON | mac-engineer | M | T1.1 |
| T1.3 | mac `Packetizer` (1184-byte fragments, sequence/frameId wrap), `AnnexB` (AVCC→Annex-B, SPS/PPS prepend), `PairingProof` (HMAC) | mac-engineer | M | T1.1 |
| T1.4 | tv `:protocol`: header, control codec, messages | tv-engineer | M | T1.1 |
| T1.5 | tv `FrameReassembler`, `LossTracker` (u16 wrap), `DecodabilityGate`, `KeyframeRequestLimiter`, stale-frame expiry | tv-engineer | **L** | T1.4 |
| T1.7 | Spec follow-ups from the T2.4 gate: keepalive scenarios (receiver sends PING every 1 s, PONG echo), plus the missing `receiver_session.feature` rows: version_mismatch, 120 s PIN wait, disconnect, STREAM_STOP, BYE while showing the PIN, `attemptsLeft` on success. Fix the Rule wording that contradicts §2.3 (the PIN wait is exempt from timeouts) and the busy scenario (B is rejected on connect) | spec-writer | M | T2.4 |
| T1.6 | tv `AudioJitterBuffer` (start threshold, catch-up, underrun) | tv-engineer | M | T1.4 |

## M2 — Domain: sessions, pairing, policies

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T2.1 | mac `DeviceDirectory` (browse events → sorted list, manual entries, dedupe by id) | mac-engineer | S | M0 |
| T2.2 | mac `SenderSession` state machine + `PairingFlow` (ports faked, `FakeClock` for timeouts / heartbeat) | mac-engineer | **L** | T1.2 |
| T2.3 | mac `StreamConfigNegotiator` (resolution / profile / codec) + `BitrateController` (AIMD) | mac-engineer | M | T1.2 |
| T2.4 | tv `ReceiverSession` state machine, `PinGenerator`, `PairingVerifier` (constant-time, 3 attempts), `HeartbeatMonitor`, `TrustStore` port | tv-engineer | **L** | T1.4 |
| T2.5 | tv domain follow-ups from the T3.2 gate, so `:transport` stays thin: `ReceiverIdentity` in `Effect.SendHelloAck`; `ProtocolErrorReceived` event; unknown message types during the handshake (§2.2); a `STREAM_RECONFIGURE` event; a `SendStreamStarted(mediaPort)` effect; adapter-failure events (media start, trust store); one `PROTOCOL_VERSION` constant. Then slim `TcpControlServer` / `ControlWireMapping` down to mapping only | tv-engineer | **L** | T3.2 |

## M3 — Networking adapters + interop

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T3.1 | mac `NWControlChannel` (TCP_NODELAY, framing, async stream of messages), `BonjourDeviceBrowser`, `KeychainTrustStore`; loopback integration tests with `NWListener` | mac-engineer | **L** | T2.2 |
| T3.2 | tv `:transport` `TcpControlServer` (one session, busy → BYE), `ControlConnection` (coroutines); JVM integration tests on localhost | tv-engineer | **L** | T2.4 |
| T3.3 | tv `:platform` `NsdAdvertiser`, `PrefsTrustStore`; `:presentation` minimal Idle/Pairing screens bound to `ReceiverSession` | tv-engineer | M | T3.2 |
| T3.4 | `:receiver-cli` fake TV + `make interop`: the Mac integration test pairs and pings the CLI | tv-engineer | M | T3.1, T3.2 |
| T3.5 | mac minimal menu bar: device list + manual "Connect to…" + PIN entry → wired to real adapters | mac-engineer | M | T3.1 |
| **CP-A** | **Emulator:** TV app shows a PIN, the Mac enters it, both show "Connected"; reconnect needs no PIN; heartbeat loss is detected when the app is killed | emulator-tester | S | T3.3–T3.5 |

## M4 — Video

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T4.1 | mac `SCKScreenSource` (display filter, 420v, 60 fps, cursor, queueDepth 3) behind the `ScreenSource` port | mac-engineer | **L** | CP-A |
| T4.2 | mac `VTH264Encoder` (realtime, low-latency RC, no reordering, forced IDR, bitrate update without restart) | mac-engineer | **L** | CP-A |
| T4.3 | mac `UDPMediaSender` + `MirroringPipeline` (capture → encode → AnnexB → packetize → send; back-pressure: drop the oldest frame, never queue) | mac-engineer | **L** | T4.1, T4.2 |
| T4.4 | tv `UdpMediaReceiver` (`:transport`) → reassembler → gate (use `DecodabilityGate.admit`, loss-first order); `MediaCodecVideoSink` (KEY_LOW_LATENCY, render immediately, csd from the first config frame). `LossTracker`: duplicates do not count as received; reset per report | tv-engineer | **L** | CP-A |
| T4.5 | Receiver reports + keyframe requests wired end-to-end; `BitrateController` → `STREAM_RECONFIGURE`. `RECEIVER_REPORT.lateFrames` = late + stale frames (update docs/protocol.md). Suppress KEYFRAME_REQUEST while there is no video surface (declined-no-surface ≠ lost frame); one immediate request when the surface appears | mac-engineer | M | T4.3, T4.4 |
| T4.6 | mac media host for Bonjour-discovered TVs: expose the resolved peer of the control connection (`NWConnection.currentPath?.remoteEndpoint` once ready) through the `ControlConnection` port and use it as the UDP host in `MediaDestination` (today only manual `host:port` works) | mac-engineer | M | T4.3 |
| **CP-B** | **Emulator:** the Mac screen appears on the TV; a moving window stays smooth; packet loss is simulated (`tc`-like drop in a debug toggle) and recovers via keyframe | emulator-tester | M | T4.5 |

## M5 — Audio

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T5.1 | mac `PCMConverter` (Float32 planar → S16LE interleaved, clipping), SCK audio stream → 5 ms packets | mac-engineer | M | CP-B |
| T5.2 | tv `AudioTrackSink` (PERFORMANCE_MODE_LOW_LATENCY) fed by `AudioJitterBuffer` (document and enforce its thread ownership) | tv-engineer | **L** | CP-B |
| **CP-C** | **Emulator:** music plays on the TV; audio lag is measured with a click-track test page, and the Mac and TV stay in sync ±80 ms | emulator-tester | S | T5.1, T5.2 |

## M6 — UX (Apple style)

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T6.1 | mac menu: SF Symbols `tv`, sections "Displays", states (searching / connecting spinner / streaming ✓ / error), Stop button, "Add TV…", settings (profile, audio, display), launch at login | mac-engineer | M | CP-C |
| T6.2 | tv screens: Idle (black, soft gradient, large name, "Ready — open the menu on your Mac"), Pairing (big PIN digits), Streaming (full screen, 2 s fade-in hint), errors | tv-engineer | M | CP-C |
| T6.3 | Localization ru/en both apps | mac-engineer / tv-engineer | S | T6.1, T6.2 |
| **CP-D** | **Emulator E2E** + screenshots of every state + a manual checklist for a real TV (`docs/real-tv-checklist.md`) | emulator-tester | M | T6.3 |

## M7 — Hardening

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T7.1 | Latency metrics: PING RTT, frame age at render, debug HUD on the TV (DPAD long-press) | tv-engineer + mac-engineer | M | CP-D |
| T7.2 | ADR-008 + implementation: protocol v2 — P-256 ECDH, PIN bound to the transcript, token proof, sealed control frames and AES-GCM media (`specs/vectors/secure_channel.json`) | mac-engineer + tv-engineer | **L** | CP-D |
| T7.3 | Resilience: Wi-Fi change, Mac sleep/wake, TV app backgrounded → clean stop and fast reconnect | mac-engineer + tv-engineer | **L** | CP-D |
| T7.5 | ADR + implementation: back-off after repeated failed pairing windows (each reconnect currently grants 3 more PIN attempts) | tv-engineer | **L** | T2.4 |
| T7.4 | Packaging: ad-hoc signed `TVCast.app` + `.dmg`; release `.apk`; README for install | tools-engineer | S | CP-D |

## M8 — Field feedback (real TV + Mac)

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T8.1 | mac menu rows highlight on hover like a native menu (accent background, white text) | mac-engineer | S | T6.1 |
| T8.2 | tv picture keeps the stream aspect ratio (fit, centre, black bars; docs/protocol.md §4.7); report the real display mode in HELLO_ACK and TXT `res` instead of 1920x1080 | tv-engineer | M | T4.4 |
| T8.3 | colour: BT.709 limited range end to end (VUI on the Mac, explicit decoder colour keys on the TV; §3.2) | mac-engineer + tv-engineer | M | T4.4 |
| T8.4 | ADR-007: TV app starts itself on a user connect from the Mac (foreground service, boot start, HELLO `intent`, no Mac retry after a TV `BYE{user}`) | tv-engineer + mac-engineer | **L** | T7.3 |
| T8.5 | periodic video delays: keyframe every 10 s; Mac App Nap off while mirroring; TV Wi-Fi low-latency lock while streaming; HUD counts stalls (frame gaps > 100 ms) | mac-engineer + tv-engineer | M | T7.1 |
| T8.6 | Mac stays "connected" after the TV app exits or the link drops, and does not recover when the TV app returns: find and fix (heartbeat ticks in the real driver, NWConnection `.waiting`/EOF/`.failed` as a loss, TV BYE before close); add an os.Logger adapter for session transitions so field tests leave a log | mac-engineer + tv-engineer | **L** | T7.3 |
| T8.7 | mac "Match TV" display mode (AirPlay-style): while mirroring, switch the captured display to a mode with the TV's aspect ratio (CGConfigureDisplayWithDisplayMode, `.forAppOnly`), restore it on stop/failure/sleep/quit; setting on by default; letterbox (T8.2) stays the fallback | mac-engineer | **L** | T8.2 |
| T8.8 | tv: a parked newcomer whose HELLO has the active sender's `deviceId` replaces the dead active session at once (docs/protocol.md §2.3 "Same sender back") | tv-engineer | M | T8.6 |
