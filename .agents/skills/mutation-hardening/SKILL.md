---
name: mutation-hardening
display-name: Mutation Hardening
description: Mutation testing with PIT (Kotlin) and Muter (Swift) for TV Cast. Use when hardening tests or reviewing gate results.
disable-model-invocation: true
user-invocable: true
---

## Tools
- **Kotlin JVM modules**: PIT (`./gradlew :<module>:pitest`).
- **Swift**: Muter (`muter run`).

## Thresholds
| Layer | Score |
|---|---|
| Domain / Protocol | ≥ 85 % |
| Adapters / Presentation | ≥ 70 % |

## Workflow
1. Run mutation testing on the changed module (`make mutation-mac MODULE=<Target>` or `./gradlew :<module>:pitest`).
2. For each surviving mutant, decide:
   - **Killable**: write a behaviour test that fails when the mutant is present. Commit `test(<scope>): kill mutant …`.
   - **Equivalent**: document in `reports/mutation/equivalent.md` with clear reasoning why the mutant cannot be killed by a behaviour test.
3. Re-run until the score meets the threshold.

## Rules
- Survivors must be killed with **behaviour tests**, not white-box assertions.
- Do not disable mutation tests or lower thresholds without an ADR and orchestrator approval.
- Equivalent mutants are acceptable only with written justification.
