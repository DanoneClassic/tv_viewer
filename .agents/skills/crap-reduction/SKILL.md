---
name: crap-reduction
display-name: CRAP Reduction
description: CRAP score gate and complexity control for TV Cast. Use when writing or reviewing Swift/Kotlin/Python code to keep complexity and risk low.
disable-model-invocation: true
user-invocable: true
---

## CRAP Formula
```
CRAP(m) = comp(m)² · (1 − cov(m))³ + comp(m)
```
- `comp(m)`: cyclomatic complexity (lizard for Swift, JaCoCo complexity for Kotlin).
- `cov(m)`: line coverage (0..1) from llvm-cov / JaCoCo.

## Thresholds
- **No function > 30** anywhere in the codebase.
- **New or changed functions ≤ 15**.

## Workflow
1. Run `make crap` (or `make crap-mac` / `make crap-tv`).
2. Reports go to `reports/crap/` (markdown + JSON).
3. If any function exceeds its threshold, lower complexity (refactor) or raise coverage (tests) before merging.

## Rules
- Keep functions small and focused.
- Extract pure helpers that are easy to unit-test.
- High complexity + low coverage = high CRAP. Fix by simplifying logic or adding behaviour tests.
