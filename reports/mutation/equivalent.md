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
| mac/Sources/CastDomain/BitrateController.swift:43 `BitrateController_43_28_1628` (`handle`, `cleanStreak == cleanReportsForIncrease`) | RelationalOperatorReplacement (`==` to `>=`) | The streak is reset to 0 the moment it reaches 3, so it can never exceed 3 and `>=` and `==` agree for every reachable state. |
| mac/Sources/CastDomain/Mirroring/MirroringPipeline.swift:102 (`release`, `sink.finish()`) | RemoveSideEffects | `release()` runs only after `run()` has left its `for try await frame in sink.frames` loop, and the sink is private to the pipeline: nothing iterates `sink.frames` afterwards, and `source.stop()` has already been called. Finishing the stream only frees a frame the stopped source might still deliver; no encode, send or error differs. A deferred keyframe whose hold-off ends during or after `release()` only calls `sink.redeliverLatest()`, which yields into that same unread stream, so it is not observable either. (A second `run()` on an ended pipeline would tell them apart, but a pipeline is single-use: a restart builds a new one through `MirroringFactory`.) |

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

## Mutants Muter 16 never wrote into the sources (T2.1, `mac/Sources/CastDomain/TVDevice.swift`)

These five mutants are **not equivalent** — each is distinguishable from the original and is
killed by an existing test — but `muter run` reports them as "survived". The cause is not a
stale build: Muter 16 applies mutants as schemata (it rewrites the sources once, guarding every
mutant with `ProcessInfo.processInfo.environment["<File>_<line>_<col>_<offset>"] != nil`), and
for these five it lists the mutant without ever writing its schema into `mac_mutated`. Its
per-mutant run therefore tests unmodified code and reports "survived".
`mac/scripts/muter-test.sh` detects this (the id is absent from `Sources`), skips the run and
records the id in `reports/mutation/mac/not-applied.txt`; `tools/muterwrap` takes exactly those
rows out of the score. Checked against `MODULE=CastDomain make mutation-mac`:
`TVDevice_77_28_2730`, `TVDevice_134_59_4722`, `TVDevice_194_34_6658`, `TVDevice_203_29_7070`
and `TVDevice_210_29_7354` are absent from the sources, while the other 11 mutants are present
and reported killed. The affected sites are conditions with comma-separated clauses and
comparisons inside trailing closures (some share a statement with a RemoveSideEffects mutant).

Because Muter never tested them, each row below was reproduced by hand: apply the mutation to
a copy, run `swift test [--filter <Suite>]` and observe a real test failure.

| file:line | mutator | before → after | killed by | reproduction |
|---|---|---|---|---|
| `TVDevice.swift:77` | RelationalOperatorReplacement | `parts.count == 2` → `!= 2` | `TVDeviceFromTXTTests.parsesValidCompleteDevice` (`res: "1920x1080"` expects `maxResolution == Resolution(1920, 1080)`) | Hand-mutated copy: `swift test --filter TVDeviceFromTXTTests` → `"fromTXT parses valid complete device"` fails: `result?.maxResolution → nil` vs expected `Resolution(1920, 1080)`. |
| `TVDevice.swift:134` | RelationalOperatorReplacement | `portInt > 0` → `< 0` (always false for `UInt16`) | `ManualEntryParseTests.parsesHostPort`, `.trimsWhitespace`, `.createsHostPortEndpoint`, `.acceptsValidPortBoundaries` (any test with an explicit numeric port) | Hand-mutated copy: `swift test --filter ManualEntryParseTests` → 5 tests fail because every explicit port is now rejected. |
| `TVDevice.swift:194` | RelationalOperatorReplacement | `$0.id == id` → `!= id` (inside `removeManual`) | `DeviceDirectoryTests.removeManualRemovesById` | Hand-mutated copy: `swift test --filter DeviceDirectoryTests` → `"removeManual removes by id"` fails: `dir.devices.isEmpty → false`. |
| `TVDevice.swift:203` | RelationalOperatorReplacement | `a.id < b.id` → `> b.id` (tie-break inside `sortedDiscovered`) | `DeviceDirectoryTests.tiedBySortedById` | Hand-mutated copy: `swift test --filter DeviceDirectoryTests` → `"devices with same name sorted by id"` fails: order is `["zzz", "aaa"]` instead of `["aaa", "zzz"]`. |
| `TVDevice.swift:210` | RelationalOperatorReplacement | `a.id < b.id` → `> b.id` (tie-break inside `sortedManual`) | `DeviceDirectoryTests.manualDevicesTiedByNameSortedById` (added on this branch, commit `49b0e85`) | Hand-mutated copy: `swift test --filter DeviceDirectoryTests` → `"manual devices with same name sorted by id"` fails: order is `["manual:zzz", "manual:aaa"]` instead of `["manual:aaa", "manual:zzz"]`. |

Adjusted score with these five left out of the run: **11 / 11 = 100 %** (domain threshold
85 %); counting them as killed, as the hand reproductions show, gives 16 / 16. Muter's own
printed score is 68 % (11/16).

If a future Muter writes these schemata, `not-applied.txt` stays empty and this section
should be deleted.

## :transport — T3.2

PIT (`STRONGER`) on `tv/transport` at the tip of `feature/T3.2-tv-tcp-control-server` (after the
quality-gate fixes: domain-driven close, bounded queues, adapter-failure handling, `ControlChannel` seam,
the API 28 close watchdog and the accept loop that survives a failed connection setup; head `3e76a1c`):
**207 / 276 detected = 75.0 %** (114 KILLED + 93 TIMED_OUT; 62 SURVIVED, 7 NO_COVERAGE), threshold 70 %.
The denominator is PIT's full count; nothing is excluded from mutation. TIMED_OUT mutants are real
detections: they are mutants that make a socket test hang (e.g. a loop that never ends, a close that
never happens) until PIT's timeout. The 69 undetected mutants fall into the groups below. Paths are
`tv/transport/src/main/kotlin/dev/tvcast/transport/`.

| file:line | mutator | why equivalent (or not deterministically testable) |
|---|---|---|
| Coroutine bodies: `ControlConnection.kt:80-84` (`incoming$1` and its `startReading` / `invokeOnCompletion` / `awaitClose` lambdas), `:129-136` (`startReading$1`), `TcpControlServer.kt:87-88` (`start$2`, `start$3`, `start$3$1`), `:107` (`close$1`, `runBlocking { loop.join() }`), `:121-125` (`runLoop`, `runLoop$2$1`, `runLoop$2$2`), `:160` (`attach$1`), `:178-181` (`accept$1`, `accept$1$1`), `SessionTicker.kt:27-29` (`ticks$1`): 48 mutants (42 SURVIVED, 6 NO_COVERAGE) | VoidMethodCallMutator (`ResultKt.throwOnFailure`), NullReturnValsMutator (`invokeSuspend` / `emit` / `$lambda$0` return), RemoveConditional EQUAL_IF/ELSE on the `COROUTINE_SUSPENDED` checks | Compiler-generated coroutine state-machine code, not source logic. `throwOnFailure` only rethrows when a continuation is resumed with an exception, and here that happens only on cancellation, when the coroutine is being torn down anyway. The return values of `launch` / `channelFlow` / `flow` / `select`-clause / `runBlocking` bodies, of the `awaitClose` block and of `collect` lambdas are thrown away by the builder. The `COROUTINE_SUSPENDED` checks guard calls whose suspension doesn't change the path taken. The writer and the reader's socket I/O were moved out of coroutines (a writer thread, `trySendBlocking`) to remove most of this noise. What's left is the minimum a `Flow`/`Channel`-based design needs. |
| `ControlConnection.kt:150` (`readFrames`, `buffer.copyOf`), `ControlWireMapping.kt:44` (`status.name.lowercase()`), `:52` (`ByeReason.wire`), `JcaHmacSha256.kt:12` (`Mac.doFinal`), `TcpControlServer.kt:137` (`ServerSocket.accept`) | VoidMethodCallMutator (removed `Intrinsics.checkNotNull*`) | Kotlin's null checks on platform-typed JDK results that are never null. Same reasoning as the `:domain` rows above. |
| `ControlWireMapping.kt:31` (`toWireMessage`, `nonce?.base64`) | RemoveConditionalMutator_EQUAL_ELSE | `Nonce` is a value class over a non-null `String`, so `nonce?.base64` compiles to a null check whose two branches both give the same reference (null or the string). |
| `TcpControlServer.kt:171` (`handle`, `is Input.Ended ->`), `:203` (`received`, `is ControlDecodeResult.Error ->`) | RemoveConditionalMutator_EQUAL_IF | Last branch of an exhaustive `when` over a sealed type: the check can only be true (same as the `ReceiverSession.dispatch` row above). |
| `TcpControlServer.kt:260` (`sendToCurrent`, `current?.send`) | RemoveConditionalMutator_EQUAL_IF | The null branch can't be reached: `StartMedia` is emitted only from Connected, which is entered through a live channel. (The row used to cover `dropCurrent` too, but its null branch is reachable: when the sender hangs up and a teardown adapter throws, `protocolError()` runs with `current` already cleared. The quality gate killed it with `TcpControlServerAdapterFailureTest` "a media receiver that fails to stop after the sender hung up does not stop the server".) |
| `TcpControlServer.kt:264` (`dropCurrent`, `current?.close()`) | RemoveConditionalMutator_EQUAL_IF | Reachable with `current == null` on that same adapter-failure path, but only from `execute`, which catches the resulting exception from `runLocally`; `protocolError()` ignores the result, so nothing changes that anyone can observe. |
| `TcpControlServer.kt:171` (`handle`, `input.connection === current` for `Ended`) | RemoveConditionalMutator_EQUAL_IF | **Race guard, not strictly equivalent.** The `Received` guard on the line above is now killed deterministically by `TcpControlServerStaleInputTest`: the `ScriptedChannel` seam orders a dropped sender's frame before the next sender's. `Ended` is sent by the server's own reader after the channel's flow completes, and nothing the test controls marks that moment. Ordering it against the next sender's input would need a hook inside the server's reader. |
| `TcpControlServer.kt:138` (`acceptLoop`, `if (!attach(...)) return`) | RemoveConditionalMutator_EQUAL_ELSE | `attach` fails only after `close()` cancelled the input channel, and by then the listening socket is closed too. A mutant that keeps looping goes straight back into `accept()`, which throws, and the loop returns anyway. |
| `TcpControlServer.kt:60` (`inputs` undelivered-element handler, return value) | NullReturnValsMutator | The handler's `Unit` result is ignored by the channel. Its behaviour, hanging up on a queued or late sender, is killed by the two lifecycle tests for senders handed over at or after close (the `is Input.Accepted` check and the `abort()` call on the same line are KILLED). |
| `ControlConnection.kt:93` (`send`, `offer(...)` result) | RemoveConditionalMutator_EQUAL_IF | `offer` is reached only when `remainingCapacity() > 1`, and only the input loop sends, so it always succeeds. The capacity boundary itself is killed by the `StalledSocket` test that queues exactly `outboundCapacity` frames. |
| `ControlConnection.kt:150` (`readFrames`, `if (delivering)`), `:81` (`incoming`'s `deliver` lambda, boolean result replaced with true), and the stdlib `all` inlined into `readFrames` (PIT reports it at `:212-213`, past the end of the file): 5 mutants | RemoveConditionalMutator_EQUAL_IF/ELSE, BooleanTrueReturnValsMutator | Since the gate's fix, a refused frame no longer ends the read: the loop keeps reading and discarding until the socket ends (a closed input would make BSD/macOS reset the connection, see `ControlConnectionTest` "close still flushes every queued frame while the peer keeps sending"). `deliver` refuses only once the flow's channel is closed, and `trySendBlocking` into a closed channel fails without effect, so feeding the decoder and offering frames after that point (always delivering, never stopping, stopping `all` early or late) only spends CPU on bytes that are thrown away either way. |
| `ControlConnection.kt:149` (`readFrames`, `if (read == END_OF_STREAM) return`, replaced with false) | RemoveConditionalMutator_EQUAL_ELSE | Not reachable as a silent change. With the check gone, `-1` goes on to `buffer.copyOf(-1)`, which throws; the reader's `finally` still counts `inputEnded` down and ends the flow, and the `CoroutineExceptionHandler` swallows the exception (killed separately by "a read that fails unexpectedly ends the stream"). Once delivery has stopped, `copyOf` is skipped and the mutant spins on a closed socket in a daemon coroutine, which no peer or server can see. |
| `ControlConnection.kt:128` (`startReading`, `compareAndSet` result replaced with false) | RemoveConditionalMutator_EQUAL_IF | The mutant starts a second reader on every call. The only second call is `close()` after `incoming()` began collecting; by then delivery has stopped, so both readers only discard, and whichever sees end of stream first counts `inputEnded` down. The bytes read and the moment the socket closes stay the same. |
| `ControlConnection.kt:63` (writer thread body), `:107` (`close`'s `onEnd = {}` lambda), `:110` (close watchdog thread body), `TcpControlServer.kt:86` (accept thread body) | NullReturnValsMutator | A `thread { }` body or a `() -> Unit` callback returns `Unit` into a caller that ignores it. |
| `ControlConnection.kt:162` (`cutOffIfStuck`, `if (!writerDone.await(...))`) | RemoveConditionalMutator_EQUAL_IF | The mutant always closes the socket after the wait. `await` returns true only once the writer has counted down, and the writer counts down in its `finally` right after closing the socket itself, so the extra `close()` hits an already-closed socket (a no-op). |
| `ControlConnection.kt:178` (`writeQueued`, `writerDone.countDown()`) | VoidMethodCallMutator | Without the count-down the watchdog always waits the full `closeTimeout` and then closes a socket the writer already closed. Only a daemon thread lives a little longer; nothing a peer or the server sees changes. |
| `ControlConnection.kt:206` (`DEFAULT_CLOSE_TIMEOUT`) | PrimitiveReturnsMutator (NO_COVERAGE) | A companion getter for a default parameter value. Tests pass an explicit `closeTimeout` wherever it matters, and a 0 default only makes a stuck peer's close immediate, which no default-configured test can see without waiting a real second. |

## :domain and :transport — T2.5

PIT (`STRONGER`) at the tip of `feature/T2.5-tv-domain-followups`:
- `:domain` **177 / 183 = 96.7 %** (threshold 85 %). The 6 undetected mutants are the ones already
  listed in the `:domain` rows above (`dispatch`'s last `when` branch, the `Nonce`/`Base64`
  null checks, `Nonce.getBase64`); none is in code T2.5 added.
- `:transport` mutation score fluctuates **74.9–75.3 %** across otherwise-identical runs
  (threshold 70 %): the TIMED_OUT mutants below are true detections (PIT waits out its timeout
  on a hung socket test), and which of them time out versus simply survive shifts by a mutant or
  two run to run under load; KILLED + SURVIVED + NO_COVERAGE stay fixed. A representative run:
  **204 / 271 = 75.3 %** (124 KILLED + 80 TIMED_OUT; 60 SURVIVED, 7 NO_COVERAGE). The coroutine,
  thread-body, accept-loop, `ControlConnection` and `JcaHmacSha256` rows of the T3.2 table still
  apply, with `TcpControlServer.kt` line numbers updated for T2.5's refactor: coroutine bodies
  `:86-88` (`start$2`/`start$3`/`start$3$1`), `:106` (`close$1`), `:120-125` (`runLoop`), `:159`
  (`attach$1`), `:177-180` (`accept$1`/`accept$1$1`); `:85` (accept thread body); `:59` (the
  `inputs` undelivered-element handler); `:132` (`ServerSocket.accept` null check); `:137`
  (`acceptLoop`, `if (!attach(...)) return`); `:253` (`dropCurrent`, `current?.close()`).
  T2.5 moved every decision (decode errors, unknown types, adapter failures) into
  `ReceiverSession`, which removed `received`, `protocolError`, `sendToCurrent` and their rows.
  What is new or moved:

| file:line | mutator | why equivalent |
|---|---|---|
| `ControlWireMapping.kt:19` (`ControlDecodeResult.toSessionEvent`, `is ControlDecodeResult.Error ->`) | RemoveConditionalMutator_EQUAL_IF | Last branch of an exhaustive `when` over the sealed `ControlDecodeResult`: once `Ok` is ruled out the check can only be true. |
| `ControlWireMapping.kt:55` (`helloAck`, `status.name.lowercase()`), `:65` (`ByeReason.wire`) | VoidMethodCallMutator (removed `Intrinsics.checkNotNull*`) | Same as the T3.2 rows (were `:44`, `:52`): null checks on JDK results that are never null. |
| `ControlWireMapping.kt:56` (`helloAck`, `nonce?.base64`) | RemoveConditionalMutator_EQUAL_ELSE | Same as the T3.2 row (was `:31`): `Nonce` is a value class over a non-null `String`, so both branches give the same reference. |
| `TcpControlServer.kt:223` (`execute`, `recipient?.send`) | RemoveConditionalMutator_EQUAL_IF | The null branch is unreachable now. `current` is cleared only together with `Disconnected` (hang-up, `close()`) or by `CloseConnection`, and the session answers both with `Advertising`, which emits no frame to the sender (an `AdapterFailure` there emits only `CloseConnection`); `RejectSecondClient` always has its newcomer. Before T2.5 the transport's own `protocolError()` sent BYE after a hang-up, which made this branch reachable. |
| `TcpControlServer.kt:170` (`handle`, `is Input.Ended ->` and `input.connection === current` for `Ended`) | RemoveConditionalMutator_EQUAL_IF | Same two T3.2 rows (were `:171`): last branch of an exhaustive `when`, and the `Ended` race guard. The `Received` guard on `:169` stays KILLED by `TcpControlServerStaleInputTest`. |

## :transport — fix/tv-transport-close-while-writing

`ControlConnection` no longer shuts its input down on `close()` (on BSD/macOS that turns late peer
bytes into a reset): it drains the socket, even when `incoming()` was never collected, sends FIN
and lingers until the peer's end of stream, bounded by `closeTimeout`. The `ControlConnection`
rows of the T3.2 table above now carry this version's line numbers; the old `readFrames`
`if (!deliver(frame)) return` row is replaced by the discard-loop rows. PIT (`STRONGER`) at the
branch tip: **211 / 288 = 73.3 %** (116 KILLED + 94 TIMED_OUT; 70 SURVIVED, 7 NO_COVERAGE,
1 RUN_ERROR), threshold 70 %.

## mac CastInfrastructure — T3.1 (quality gate)

`MODULE=CastInfrastructure make mutation-mac` cannot run on this module: Muter 16's schemata
rewrite of `NWControlChannel.send` turns the one-line completion closure
`{ error in if error == nil { sent.resume() } else { sent.resume(throwing: …) } }` into
`if ProcessInfo…["NWControlChannel_48_26_2125"] != nil { return } else { return }`, i.e. the
**baseline** build drops the original body, `send` never resumes (`SWIFT TASK CONTINUATION
MISUSE` in the log) and the baseline run is cut off at 120 s. This is a Muter bug, not a product
bug (the unmutated suite passes 25/25 runs). Muter therefore ran on the other eight files
(`FILES=…`): **20/24 = 83.3 %**, and NWControlChannel was mutated by hand (Muter's 7 operators
plus 8 extra): 12 killed (4 of them by the suite's 1-minute time limit), 3 equivalent (below).

| file:line | mutator | why equivalent / not a real survivor |
|---|---|---|
| `KeychainTrustStore.swift:43` (`removeToken`, `status != errSecItemNotFound`), `:56` (`check`, `status == errSecSuccess`) | RelationalOperatorReplacement | **False survivors.** Applied by hand, both are killed (`removingAnUnknownReceiverIsNotAnError`, `savedTokenIsReadBackForTheSameReceiver`). Same Muter schemata defect on single-statement bodies as `NWControlChannel.send`. Real score for the eight files: 22/24 after these, 23/24 with `8091cd1`. |
| `BonjourDeviceBrowser.swift:40` (`publish`, forwarding translator events) | RemoveSideEffects | Killed by `8091cd1` (`anAdvertisedReceiverIsFound`, a real mDNS advertisement via NWListener). |
| `BonjourDeviceBrowser.swift:44` (`react`, forwarding reset events) | RemoveSideEffects | Not killable at this level: the events come from `BrowserReaction`/`BonjourBrowseTranslator.handle` (unit-tested) and are only produced when NWBrowser enters `.waiting`/`.failed`, which a test cannot provoke without taking the network down. The line is a pure forward. |
| `NWControlChannel.swift:89` (`finish`, `connection.stateUpdateHandler = nil`) | manual: statement removed | Only breaks a retain cycle (handler → self); no event, byte or stream end changes. A leak, not behaviour. |
| `NWControlChannel.swift:88` (`finish`, `sink = nil`) | manual: statement removed | The continuation is already finished; `yield` on a finished `AsyncStream.Continuation` is a documented no-op. |
| `NWControlChannel.swift:74` (`receiveNext`, `maximumLength: 65536` → `1`) | manual: constant | Reads become 1 byte each; `ControlFrameDecoder` handles partial reads (`aFrameWrittenByteByByteArrivesAsOneMessage`), so only throughput changes. |

## SessionLogLines (tv :transport), session log branch

| file:line | mutator | why equivalent |
|---|---|---|
| `SessionLogLines.kt:34` (`label`, `simpleName ?: "Unknown"`) | RemoveConditionalMutator | `simpleName` is null only for anonymous or local classes; every `SessionState` is a named sealed type, so the fallback is unreachable. |
| `SessionLogLines.kt:38` (`audio`, trailing `?: "none"` check) | RemoveConditionalMutator | The null case is already decided by the safe call (`audio=none` is asserted); the second check sits on the non-null path of `let`, whose block never returns null. |
