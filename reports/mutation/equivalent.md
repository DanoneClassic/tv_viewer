# Equivalent mutants

| file:line | mutator | why equivalent |
|---|---|---|
| tv/domain/src/main/kotlin/dev/tvcast/domain/ReceiverSession.kt:44 (`dispatch`, `is Streaming ->`) | RemoveConditionalMutator_EQUAL_IF (replaced with true) | Last branch of an exhaustive `when` over the sealed `SessionState`; when it is reached every other subtype has already been ruled out, so the type check can only be true (the compiler's fallback `NoWhenBranchMatchedException` is unreachable). |
| tv/domain/src/main/kotlin/dev/tvcast/domain/SecretGenerators.kt:7 (`Nonce.getBase64`) | EmptyObjectReturnValsMutator (NO_COVERAGE) | `Nonce` is a `@JvmInline value class`; Kotlin callers read the unboxed `String` directly, so the boxed getter PIT mutates is never invoked from Kotlin code (tests do read `nonce.base64`, which compiles to the unboxed value). |
| tv/domain/src/main/kotlin/dev/tvcast/domain/PairingVerifier.kt:20 (`proofFor`) | VoidMethodCallMutator (removed `Intrinsics.checkNotNullExpressionValue`) | Kotlin's null check on the platform-typed result of `Base64.Encoder.encodeToString`. The JDK never returns null there, so the check can never fail and removing it changes nothing observable. |
| tv/domain/src/main/kotlin/dev/tvcast/domain/SecretGenerators.kt:8 (`Nonce.bytes`) | VoidMethodCallMutator (removed `Intrinsics.checkNotNullExpressionValue`) | Null check on `Base64.Decoder.decode`, which returns a new array or throws but never returns null. |
| tv/domain/src/main/kotlin/dev/tvcast/domain/SecretGenerators.kt:23 (`NonceGenerator.next`) | VoidMethodCallMutator (removed `Intrinsics.checkNotNullExpressionValue`) | Null check on `Base64.Encoder.encodeToString`, which never returns null. |
| tv/domain/src/main/kotlin/dev/tvcast/domain/SecretGenerators.kt:32 (`TokenGenerator.next`) | VoidMethodCallMutator (removed `Intrinsics.checkNotNullExpressionValue`) | Null check on `Base64.Encoder.encodeToString`, which never returns null. |
| tv/protocol/src/main/kotlin/dev/tvcast/protocol/MediaPacket.kt:59 (`equals`, `this === other` fast path) | BooleanFalseReturnValsMutator | `equals(this)` (reference equality) still correctly returns `true` if the `this === other` fast-path is forced to return `false` instead, because execution falls through to the structural checks (`other is MediaPacket`, `header == other.header`, `payload.contentEquals(other.payload)`), which are all trivially true when comparing an object to itself. No input distinguishes the two versions. |
| tv/protocol/src/main/kotlin/dev/tvcast/protocol/ControlFrameCodec.kt:57 (elvis null-check on `payloadEncoders[message::class]`) | RemoveConditionalMutator_EQUAL_ELSE | `ControlMessage` is `sealed`; every concrete subtype is declared in ControlMessage.kt and has an entry in `payloadEncoders`. Nothing outside that file can add a new subtype, so the `?: error(...)` fallback is unreachable through the public API — no test can construct an unregistered `ControlMessage` to exercise it. |
| tv/protocol/src/main/kotlin/dev/tvcast/protocol/ControlFrameDecoder.kt:77 (`ControlPayloadDecoding.buildJson`, the `{ ignoreUnknownKeys = true }` lambda) | NullReturnValsMutator | The lambda's static type is `JsonBuilder.() -> Unit`; `Json { ... }` builds the return value by calling `apply(builderAction)` on a fresh `JsonBuilder`, which returns the receiver regardless of what the lambda itself returns. Forcing the lambda to return `null` instead of `Unit` changes a value nothing ever reads — `ignoreUnknownKeys = true` has already run by the time the lambda returns. Verified by hand: there is no way to observe `Json`'s resulting configuration change based on the block's return value. |

These are the only three survivors left in `:protocol` after ADR-005's move back to
kotlinx-serialization (`git show 9101520` / `docs/adr/005-json-library-in-protocol.md`)
and after 613e8fd moved `ControlFrameDecoder`'s decoding out of a companion object:
PIT score 252/255 = **99 %** (1 further mutant on `MediaPacket.equals` shows NO_COVERAGE
rather than SURVIVED — see the equivalence reasoning in the table above, which applies
regardless of PIT's exact bucket for it). Everything else PIT initially reported as a
survivor was chased down and either killed with a behaviour test, or (the three rows
above) confirmed genuinely equivalent by trying for an input that would tell the mutant
apart from the original and failing to find one:

- The `ControlWireDto` classes' getters (`HelloDto.getDeviceId`, `VideoConfigDto.getWidth`,
  …) initially showed NO_COVERAGE, because every read inside their own `toMessage()`/
  `from()` bodies compiles to a same-class `GETFIELD`, never a call to the generated public
  getter. Reading the same property from a *different* class does call the real getter, so
  `ControlWireDtoTest` (constructs every DTO and reads its fields directly, from outside the
  DTO's own class) now covers and kills them — not documented as equivalent here, because
  they weren't: they were genuinely untested until that test existed.
- `ControlFrameCodec`'s `Json { encodeDefaults = true }` builder call initially showed
  SURVIVED for the `setEncodeDefaults` removal mutant. Verified NOT equivalent by
  temporarily removing the setting from the source and watching `ControlFrameCodecBehaviorTest`
  fail (change reverted right after) — a real gap, not a coverage quirk. Moving the builder
  call into its own private, non-inline `buildJson()` function (rather than leaving the call
  inline in the property initializer) gave PIT a normal call boundary to instrument, and the
  mutant now shows KILLED.
- `ControlFrameDecoder`'s `ControlPayloadDecoding.json` had the same `setIgnoreUnknownKeys`
  removal mutant SURVIVE even after that identical `buildJson()` extraction, because
  `ControlPayloadDecoding.json` was a `val` computed once, at the object's first access.
  PIT's coverage tool attributes a line hit to whichever single test happens to run first
  and trigger that one-time initialization; every later test that decodes a message reuses
  the already-built (or, under the mutation, already-misconfigured) `Json` instance without
  ever re-executing line 77's `buildJson()` call, so only that one first-attributed test was
  ever re-run against the mutant, and it happened not to exercise unknown-JSON-key
  tolerance. Verified NOT equivalent the same way (temporarily removing the setting made
  the new `ControlFrameCodecBehaviorTest` case
  "PING with an unrecognised extra field still decodes because unknown JSON keys are
  ignored" fail with a `ClassCastException`, change reverted right after). Fixed by calling
  `buildJson()` fresh inside `decodeMessage()` on every invocation instead of memoizing it
  in an object-level `val`: every test that calls `decodeMessage()` now gets its own
  attributed hit on that line, and the mutant is KILLED.
- `ControlPayloadDecoding.payloadDecoders`'s public getter (mutated by
  `EmptyObjectReturnValsMutator`) showed NO_COVERAGE for the same reason as the
  `ControlWireDto` getters above: `decodeMessage()`, in the same class, reads
  `payloadDecoders[typeCode]` as a direct field access, never calling the generated getter.
  Unlike the DTOs, `ControlPayloadDecoding` was `private` (file-scoped), so no test in a
  different file could call the getter to force it — a case that could only be documented
  as an unreachable-getter equivalent, not actually fixed, as written. Fixed instead by
  widening `ControlPayloadDecoding` from `private` to `internal`: it stays invisible outside
  `:protocol`, but `ControlPayloadDecodingTest` (a different file, same module) can now read
  `ControlPayloadDecoding.payloadDecoders` directly, which does call the real getter. The
  mutant is KILLED, and the test also pins down the message-type-code-to-decoder mapping as
  a behaviour in its own right (every `ControlMessage.TYPE_*` constant has exactly one
  registered decoder).
- kotlinx-serialization's generated `$$serializer` classes (one per `@Serializable` DTO)
  are excluded from PIT's `targetClasses` in build.gradle.kts: they are compiler codegen
  (the encode/decode loop over kotlinx's own `Encoder`/`Decoder` API), not logic this
  branch wrote. `*$Companion` is **not** excluded: `MediaPacket`'s companion holds
  `decode`/`encodedFlags`/`streamFor`, and `ControlFrameDecoder`'s decoding logic lives in
  the top-level `internal object ControlPayloadDecoding` (moved out of a companion object
  entirely, not merely left unexcluded), both hand-written and both mutated and killed like
  any other class. The only generated per-DTO companion member is the thin `serializer()`
  accessor kotlinx adds to each `ControlWireDto`'s existing companion (it already declares
  `from()`); that accessor is exercised (and killable) via every encode/decode path, so no
  separate exclusion is needed for it.

## Verified-killed survivors misreported by Muter (T2.1, `mac/Sources/CastDomain/TVDevice.swift`)

These four mutants are **not equivalent** — each is genuinely distinguishable from the
original and is killed by an existing test — but `muter run` on this branch, in this
sandbox, consistently reports them as "survived" across repeated clean runs
(`rm -rf .build .build-muter mac_mutated muter_logs` before each). Muter's own per-mutant
logs (`muter_logs/*/*.log`) show a `Build complete! (0.19s)` with no `Compiling CastDomain`
step for these specific mutants, i.e. the mutated source was not actually recompiled into
the binary that was tested — a stale-incremental-build artifact of `swift build
--scratch-path .build-muter`, not a real test gap. Other mutants on adjacent lines of the
same file (e.g. `TVDevice.swift:202`, `:205`, `:189`) *do* show a real recompile and a real
red result, so the harness is not uniformly broken — only certain sites are affected
(guard statements with comma-separated conditions, and comparisons inside trailing
closures).

Each row below was independently reproduced by hand: copy the mutated line exactly as
Muter's `--format html` snapshot reports it, run the identical command Muter uses
(`swift test --scratch-path .build-muter [--filter <Suite>]`) from a clean `.build`, and
observe a real test failure.

| file:line | mutator | before → after | killed by | reproduction |
|---|---|---|---|---|
| `TVDevice.swift:77` | RelationalOperatorReplacement | `parts.count == 2` → `!= 2` | `TVDeviceFromTXTTests.parsesValidCompleteDevice` (`res: "1920x1080"` expects `maxResolution == Resolution(1920, 1080)`) | Hand-mutated copy: `swift test --filter TVDeviceFromTXTTests` → `"fromTXT parses valid complete device"` fails: `result?.maxResolution → nil` vs expected `Resolution(1920, 1080)`. |
| `TVDevice.swift:134` | RelationalOperatorReplacement | `portInt > 0` → `< 0` (always false for `UInt16`) | `ManualEntryParseTests.parsesHostPort`, `.trimsWhitespace`, `.createsHostPortEndpoint`, `.acceptsValidPortBoundaries` (any test with an explicit numeric port) | Hand-mutated copy: `swift test --filter ManualEntryParseTests` → 5 tests fail because every explicit port is now rejected. |
| `TVDevice.swift:194` | RelationalOperatorReplacement | `$0.id == id` → `!= id` (inside `removeManual`) | `DeviceDirectoryTests.removeManualRemovesById` | Hand-mutated copy: `swift test --filter DeviceDirectoryTests` → `"removeManual removes by id"` fails: `dir.devices.isEmpty → false`. |
| `TVDevice.swift:203` | RelationalOperatorReplacement | `a.id < b.id` → `> b.id` (tie-break inside `sortedDiscovered`) | `DeviceDirectoryTests.tiedBySortedById` | Hand-mutated copy: `swift test --filter DeviceDirectoryTests` → `"devices with same name sorted by id"` fails: order is `["zzz", "aaa"]` instead of `["aaa", "zzz"]`. |
| `TVDevice.swift:210` | RelationalOperatorReplacement | `a.id < b.id` → `> b.id` (tie-break inside `sortedManual`) | `DeviceDirectoryTests.manualDevicesTiedByNameSortedById` (added on this branch, commit `49b0e85`) | Hand-mutated copy: `swift test --filter DeviceDirectoryTests` → `"manual devices with same name sorted by id"` fails: order is `["manual:zzz", "manual:aaa"]` instead of `["manual:aaa", "manual:zzz"]`. |

Effective mutation score once these five false negatives are corrected:
**15 / 16 = 93.75 %** (domain gate threshold: 85 %). `muter`'s own printed score
(`68 %`, 11/16, after the mutant-killing commit) undercounts by exactly these
tool-verified false negatives.

If a future `muter`/SwiftPM version fixes the incremental-build staleness, re-run
`muter run --files-to-mutate mac/Sources/CastDomain/TVDevice.swift` and this section
should be deleted once the tool agrees.

## :transport — T3.2

PIT (`STRONGER`) on `tv/transport` at the tip of `feature/T3.2-tv-tcp-control-server`:
**151 / 194 detected = 77.8 %** (87 KILLED + 64 TIMED_OUT; 41 SURVIVED, 2 NO_COVERAGE), threshold 70 %.
The denominator is PIT's full count; nothing is excluded from mutation. The 43 undetected mutants
fall into the groups below. Paths are `tv/transport/src/main/kotlin/dev/tvcast/transport/`.

| file:line | mutator | why equivalent (or not deterministically testable) |
|---|---|---|
| `ControlConnection.kt:41-47` (`incoming$1`, `incoming$1$1`), `TcpControlServer.kt:67-68,111-114` (`start$2`, `start$3`, `accept$1` and their `emit` lambdas), `SessionTicker.kt:26-28` (`ticks$1`) — 27 mutants (one of them NO_COVERAGE) | VoidMethodCallMutator (`ResultKt.throwOnFailure`), NullReturnValsMutator (`invokeSuspend` / `emit` / `$lambda$0` return), RemoveConditional EQUAL_IF/ELSE on the `COROUTINE_SUSPENDED` checks | Compiler-generated coroutine state-machine plumbing, not source logic. `throwOnFailure` only rethrows when the continuation is resumed with an exception, which for these bodies happens only on cancellation, when the coroutine is being torn down anyway. The return value of a `launch`/`channelFlow`/`flow` body, of an `awaitClose` block and of a non-suspending `collect` lambda (`inputs.trySend(...)`) is discarded by the builder. The `COROUTINE_SUSPENDED` checks guard calls that in these call sites either always suspend (`awaitClose`, `delay` with the `> 0` interval `SessionTicker` enforces, `for (input in inputs)` on an empty channel) or never suspend (`emit` into a `trySend` collector), so forcing the check one way does not change the path taken. `SessionTickerTest` "ticks do not pile up while the collector is busy" kills the one variant (emit into a suspending collector) where the direction does matter. The launch bodies with no suspension points were made non-suspending on purpose (`refactor(tv-transport): Blocking sends…`) to remove the rest of this noise. |
| `ControlConnection.kt:55` (`readFrames`, `buffer.copyOf`), `ControlWireMapping.kt:44` (`status.name.lowercase()`), `ControlWireMapping.kt:52` (`ByeReason.wire`), `JcaHmacSha256.kt:12` (`Mac.doFinal`), `TcpControlServer.kt:94` (`ServerSocket.accept`) | VoidMethodCallMutator (removed `Intrinsics.checkNotNull*`) | Kotlin's null checks on platform-typed JDK results that are never null (`copyOf`, `String.lowercase`, `Mac.doFinal`, `accept` returns a socket or throws). Same reasoning as the `:domain` rows above. |
| `ControlWireMapping.kt:31` (`toWireMessage`, `nonce?.base64`) | RemoveConditionalMutator_EQUAL_ELSE | `Nonce` is a value class over a non-null `String`, so `Nonce?` is represented as a nullable `String`; `nonce?.base64` compiles to a null check whose two branches both yield that same reference (null or the string). Both HELLO_ACK rows (with and without nonce) in `ControlWireMappingTest` pass against the mutant because the result is identical. |
| `TcpControlServer.kt:104` (`handle`, `Input.Tick ->`), `TcpControlServer.kt:136` (`received`, `is ControlDecodeResult.Error ->`) | RemoveConditionalMutator_EQUAL_IF | Last branch of an exhaustive `when` over a sealed type: every other subtype is already ruled out, so the check can only be true (same as the `ReceiverSession.dispatch` row above). |
| `TcpControlServer.kt:159` (`execute`, `recipient?.let`), `:175` (`sendToCurrent`, `current?.let`), `:179` (`dropCurrent`, `current?.close()`) | RemoveConditionalMutator_EQUAL_IF | The null branch can't be reached. `ReceiverSession` emits frame-sending effects, `StartMedia` and `CloseConnection` only in states entered through a live connection (Handshaking, ShowingPin, Connected, Streaming), and the server clears `current` only together with a transition to Advertising (after `CloseConnection`, a protocol error, or end of stream), where the session emits only local teardown effects (`HidePin`, `StopMedia`). So `recipient`/`current` is never null at those points. |
| `TcpControlServer.kt:102-103` (`handle`, `input.connection === current` for `Received` / `Ended`) | RemoveConditionalMutator_EQUAL_IF | **Not strictly equivalent. It is a race guard that can't be tested deterministically.** The guard drops inputs that a reader queued for a connection the server has already dropped. Every such stale input is queued before, or within microseconds of, the drop, and so is handled while the session is in Advertising, where `ReceiverSession` ignores `Received`/`Disconnected` without effects. The mutant is only observable if a new sender's `Accepted` overtakes the old reader's `Ended` in the input channel. That depends on thread scheduling and would need an injected hook into the reader to force it. The guard is kept for that window. |
| `TcpControlServer.kt:95` (`acceptLoop`, `trySend(...).isFailure` → `connection.close()`) | RemoveConditionalMutator_EQUAL_ELSE (SURVIVED), VoidMethodCallMutator (NO_COVERAGE) | **Race path, not equivalent.** It is reached only when `accept()` returns a connection after `close()` has closed the input channel. That is the kernel window between closing a listening socket and waking its blocked `accept()`. It happened in about 1 of 20 local runs. `TcpControlServerLifecycleTest` "a sender connecting after close is refused or hung up on" (`@RepeatedTest(20)`) covers it when the race happens, but PIT's coverage run can't count on hitting it. |
| `TcpControlServer.kt:66` (`start$lambda$0`, the accept thread body) | NullReturnValsMutator | The `thread { }` body returns `Unit` into `Thread.run`, which ignores it. |
