---
name: mutation-hardening
description: Mutation testing on this project (PIT for Kotlin, Muter for Swift) — mutant types, how to recognise an equivalent mutant, and how to kill survivors with behaviour tests rather than implementation tests. Use when running make mutation or when a score is under threshold.
---

# Mutation hardening

Coverage says a line *ran*. Mutation testing says a test would *notice* if the line were wrong. The thresholds are **≥ 85 %** for domain and protocol, and **≥ 70 %** for adapters and presentation.

## Tools
- Kotlin: PIT (`./gradlew :protocol:pitest`) with the `STRONGER` mutator group plus `EXTENDED` on pure modules. Reports go to `tv/<module>/build/reports/pitest/`.
- Swift: Muter (`make mutation-mac MODULE=CastProtocol`), configured by `mac/muter.conf.yml`. Reports go to `reports/mutation/mac/`.

## Mutant types and the test that kills each

| Mutant | Example | Killing test |
|---|---|---|
| Conditional boundary | `<` → `<=` | Test **both** sides: exactly the limit and one below (249 ms / 250 ms; 1184 / 1185 bytes) |
| Negated conditional | `==` → `!=` | Include a case where the condition is true *and* one where it is false |
| Math | `+` → `-`, `%` wrap | Wrap-around examples: seq 65535 → 0, frameId 2³²−1 → 0 |
| Increments | `i++` → `i--` | Assert on the *sequence* of outputs, not only the count |
| Return values | `return x` → `return 0 / null / false` | Assert the exact value, not just non-null |
| Void-call removal | `sink.send(pkt)` removed | Assert the observable effect on the fake port (the packet arrived) |
| Remove conditional | `if (dup) return` → always false | A duplicate-fragment scenario that would double-count |
| Swift: `ROR`, `RemoveSideEffects`, `ChangeLogicalConnector` (`&&` ↔ `\|\|`) | `a && b` → `a \|\| b` | A row where exactly one operand is true |

## Equivalent mutants
A mutant is **equivalent** if no input can tell it apart from the original. Examples:
- `i < n` → `i != n` in a loop where `i` only ever increments by 1 from 0.
- Mutating a log message, or a `precondition` whose failure is unreachable because of earlier validation.
- `max(a, b)` when a guard earlier already guaranteed `a ≥ b`.

Before you declare one equivalent, try for 2 minutes to write an input that distinguishes it. If it really is equivalent, consider **simplifying the code** so the mutant disappears (often the redundant guard is dead code). Only then record it in `reports/mutation/equivalent.md` as `file:line · mutator · why it is equivalent`.

## Rules for killing survivors
1. Kill it through the **public behaviour** that the mutated line exists to serve. Ask "which user-visible or wire-visible outcome would break?" and assert that outcome.
2. Prefer adding a row to an existing parameterized test or Gherkin `Examples:` table over writing a new test method.
3. Never expose internals (`@VisibleForTesting`, `internal` just for tests) only to kill a mutant. If you feel you need that, the behaviour is under-specified, so add a spec row.
4. Commit `test(<scope>): kill <mutator> mutant in <function>`.
