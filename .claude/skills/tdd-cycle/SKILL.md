---
name: tdd-cycle
description: How to keep a strict red-green-refactor rhythm in small steps on this project (Swift swift-testing and Kotlin JUnit5), with examples of good and bad tests. Use whenever writing or changing production code.
---

# TDD cycle

## The loop (each turn should take minutes, not hours)

1. **Pick the next smallest behaviour.** Start with the degenerate case (empty, zero, one fragment), then the typical case, then boundaries (wrap-around, max size, exactly at the timeout).
2. **Red.** Write *one* test and run only that suite. Read the failure message, which must fail **for the expected reason**. A compile error is fine as the first red when the API does not exist yet, but it must become an assertion failure before you go green.
   Commit: `test(<scope>): <behaviour in words>`.
3. **Green.** Write the simplest code that passes. Hard-coding is allowed while it takes the next test to force generality (triangulation).
   Commit: `feat(<scope>): <behaviour>`.
4. **Refactor.** With the tests green, remove duplication, name things, extract functions, and lower CRAP. Do not add behaviour here.
   Commit: `refactor(<scope>): …` (skip it if nothing changed).
5. Repeat. Every ~5 cycles, run the full platform suite plus `make arch`.

Several `test` + `feat` pairs per branch are normal and desired. **Never** put test and implementation in one commit, because the quality-gate checks the order.

## What makes a good test here

| Good | Bad |
|---|---|
| Asserts **observable output** at a public API: bytes out, state emitted, message sent to a fake port | Asserts private fields, call counts on internal collaborators, or the order of internal calls |
| One reason to fail per test, or per example row | Ten asserts over unrelated behaviours |
| Deterministic: an injected `Clock` or RNG, virtual time | `sleep`, `Date()`, real sockets in unit tests |
| Named after behaviour: `dropsIncompleteFrameWhenNewerFrameCompletes` | `testReassembler2`, `testHappyPath` |
| Data-driven over spec rows and vectors | Copy-pasted tests with magic numbers from nowhere |
| Fails if the production line is deleted or mutated | Passes with the method body replaced by `return default` |

### Swift example (good)
```swift
@Suite struct PacketizerTests {
    @Test(arguments: [(0, 1), (1184, 1), (1185, 2), (2368, 2), (2369, 3)])
    func splitsAccessUnitIntoMtuSizedFragments(size: Int, expectedFragments: Int) {
        var packetizer = Packetizer(stream: .video, maxPayload: 1184)
        let packets = packetizer.packetize(frame: Data(count: size), timestamp: 0, keyframe: false)
        #expect(packets.count == expectedFragments)
        #expect(packets.allSatisfy { $0.header.fragmentCount == expectedFragments })
    }
}
```
(Whether a 0-byte frame produces 1 packet or 0 is a spec decision, so check `specs/` first.)

### Kotlin example (good)
```kotlin
@Test
fun `requests at most one keyframe per 250 ms`() {
    val clock = FakeClock()
    val limiter = KeyframeRequestLimiter(minInterval = 250.milliseconds, clock)
    assertThat(limiter.tryRequest()).isTrue()
    clock.advance(249.milliseconds)
    assertThat(limiter.tryRequest()).isFalse()
    clock.advance(1.milliseconds)
    assertThat(limiter.tryRequest()).isTrue()
}
```
The boundary pair 249/250 kills the `<` ↔ `<=` mutant.

### Bad (tests the implementation)
```kotlin
verify(reassembler, times(3)).addFragment(any())   // how, not what
assertThat(reassembler.pending.size).isEqualTo(2)  // private detail, breaks on refactor
```

## Stuck?
- A test that is hard to write means the design is wrong. Introduce a port, or split the class.
- If you cannot make it green in ~15 minutes, revert to the last green state (`git stash`) and take a smaller step.
- If a bug is found later, first write a test that reproduces it (`test(<scope>): reproduce …`), then fix it with `fix(<scope>): …`.
