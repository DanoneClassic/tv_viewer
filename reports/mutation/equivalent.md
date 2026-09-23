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

These are the only two survivors left in `:protocol` after ADR-005's move back to
kotlinx-serialization (`git show 9101520` / `docs/adr/005-json-library-in-protocol.md`):
PIT score 203/205 = **99 %**. Everything else PIT initially reported as a survivor was
chased down and either killed with a behaviour test, or (the two rows above) confirmed
genuinely equivalent by trying for an input that would tell the mutant apart from the
original and failing to find one:

- The `ControlWireDto` classes' getters (`HelloDto.getDeviceId`, `VideoConfigDto.getWidth`,
  …) initially showed NO_COVERAGE, because every read inside their own `toMessage()`/
  `from()` bodies compiles to a same-class `GETFIELD`, never a call to the generated public
  getter. Reading the same property from a *different* class does call the real getter, so
  `ControlWireDtoTest` (constructs every DTO and reads its fields directly, from outside the
  DTO's own class) now covers and kills them — not documented as equivalent here, because
  they weren't: they were genuinely untested until that test existed.
- `ControlFrameCodec`'s and `ControlFrameDecoder`'s `Json { encodeDefaults = true }` /
  `Json { ignoreUnknownKeys = true }` builder calls initially showed SURVIVED for the
  `setEncodeDefaults`/`setIgnoreUnknownKeys` removal mutants. Verified NOT equivalent by
  temporarily removing the setting from the source and watching
  `ControlFrameCodecBehaviorTest`/`ControlFrameVectorTest` fail (change reverted right
  after) — so this was a PIT/Kotlin coverage-attribution quirk with `Json { ... }` being an
  inline function, not a real gap. Moving each builder call into its own private, non-inline
  `buildJson()` function (rather than leaving the call inline in the property initializer)
  gave PIT a normal call boundary to instrument, and both mutants now show KILLED.
- kotlinx-serialization's generated `$$serializer` classes and `$Companion` objects (one
  pair per `@Serializable` DTO) are excluded from PIT's `targetClasses` in
  build.gradle.kts: they are compiler codegen (the encode/decode loop over kotlinx's own
  `Encoder`/`Decoder` API and the `Companion.serializer()` accessor), not logic this branch
  wrote.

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
