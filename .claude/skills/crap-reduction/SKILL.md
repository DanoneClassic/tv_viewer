---
name: crap-reduction
description: How to read the CRAP report (make crap) and which refactorings lower complexity — extract function, polymorphism or lookup tables instead of conditionals, guard clauses. Use when a function exceeds the CRAP threshold or when refactoring.
---

# CRAP reduction

`CRAP(m) = comp(m)² × (1 − cov(m))³ + comp(m)`

- comp = cyclomatic complexity (lizard CCN for Swift, JaCoCo `COMPLEXITY` for Kotlin).
- cov = line coverage of that function, from 0 to 1.
- Gate: every function must be ≤ **30**, and new or changed functions ≤ **15**.

| comp | cov 0 % | cov 50 % | cov 80 % | cov 100 % |
|---|---|---|---|---|
| 5 | 30 | 8.1 | 5.2 | 5 |
| 10 | 110 | 22.5 | 10.8 | 10 |
| 15 | 240 | 43.1 | 16.8 | 15 |
| 20 | 420 | 70 | 23.2 | 20 |

Read the table this way. Coverage alone can bring CRAP down to comp, but not below it. A function with comp > 15 can **never** pass the gate for new code, so it must be split.

## Reading the report
`make crap` writes `reports/crap/crap.md` (sorted by score, worst first) and `crap.json`. Columns: `score · comp · cov · file:line · function`.
Decide what to do:
1. **High score, low coverage, low comp:** write the missing behaviour tests. That is the cheapest fix.
2. **comp > 10:** refactor the structure. Coverage cannot save it.
3. **A generated or trivial adapter shows up:** do not exclude it silently. Add it to `tools/crap/allowlist.toml` with a reason, and the quality-gate reviews every entry.

## Refactorings that lower comp

**Guard clauses** (flatten the nesting; each `if` stays, but the paths become linear and readable, and it usually enables the next step):
```swift
guard data.count >= 16 else { return nil }
guard version == 1 else { return nil }
guard fragmentIndex < fragmentCount else { return nil }
```

**A table instead of a switch or if-chain** (comp drops to about 1):
```kotlin
private val decoders: Map<Int, (JsonObject) -> ControlMessage> = mapOf(
    0x01 to ::decodeHello, 0x02 to ::decodeHelloAck, /* … */
)
fun decode(type: Int, json: JsonObject) = decoders[type]?.invoke(json) ?: ControlMessage.Unknown(type)
```

**Polymorphism or a state pattern instead of switching on state** (the session state machines):
```swift
protocol SessionState { func handle(_ event: Event, _ ctx: Context) -> (SessionState, [Effect]) }
// Idle, Connecting, Handshaking… each handles only the events it cares about
```
Keep a pure `transition(state, event) -> (state, effects)` function. It is easy to test with example tables.

**Extract function** (split a pipeline into named steps):
`handleDatagram` → `parseHeader` · `trackLoss` · `insertFragment` · `emitCompletedFrames`.

**Replace boolean flags with separate functions or types:** `send(x, isKeyframe: Bool, isConfig: Bool)` becomes `Flags` as an OptionSet or enum, or separate entry points.

**Remove duplicated conditions** by computing them once into a well-named value (`let isStale = now - firstArrival > staleLimit`).

After each refactoring, run the tests (green), then `make crap` again, and commit `refactor(<scope>): reduce complexity of X (CRAP a → b)`.
