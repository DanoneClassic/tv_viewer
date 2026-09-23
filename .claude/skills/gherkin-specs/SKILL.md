---
name: gherkin-specs
description: How to write Gherkin scenarios with example tables (and golden JSON vectors) that are executed by both Cucumber-JVM (tv) and the Swift ExamplesTable loader (mac), designed so each row kills specific mutants. Use when writing or extending specs/.
---

# Gherkin specs

`specs/` is shared by both platforms:
- **Kotlin** runs the features with Cucumber-JVM (step definitions in `tv/<module>/src/test/kotlin/…/steps`).
- **Swift** does not run Gherkin steps. `TestSupport.ExamplesTable` loads the `Examples:` table of a named `Scenario Outline`, and a parameterized `@Test` executes each row. So **every Swift-relevant rule must live in a Scenario Outline with a table**. Free-form steps are only for flows the TV side exercises.

## Shape
```gherkin
Feature: Frame reassembly
  Rule: a frame is delivered only when all of its fragments have arrived

  Scenario Outline: fragments arriving in any order
    Given a reassembler for the video stream
    When fragments <arrivals> of frame 7 with fragmentCount <count> arrive
    Then completed frames are <completed>

    Examples: complete, incomplete, duplicate
      | arrivals  | count | completed |
      | 0         | 1     | [7]       |
      | 0,1,2     | 3     | [7]       |
      | 2,0,1     | 3     | [7]       |
      | 0,2       | 3     | []        |
      | 0,0,1     | 2     | [7]       |
      | 0,1,1     | 2     | [7]       |
```

## Rules for meaningful mutation
1. **Boundaries in pairs:** `limit − 1`, `limit` and `limit + 1` go in adjacent rows (payload 1183/1184/1185, stale 99/100/101 ms, seq 65535→0).
2. **One reason to differ per row:** each row changes one input relative to its neighbour, so a surviving mutant points at exactly one rule.
3. **Both truth values** of every condition, including combined ones (`keyframe && config`: TT, TF, FT, FF).
4. **Expected values are explicit and concrete**: `[7]` or `0x21`, never "valid" or "works".
5. **No implementation words** in steps (no "map", "buffer array", "calls decode"). Describe observable input and output.
6. Use the Rule keyword to group rows by the protocol clause they pin (`docs/protocol.md §4.2`).

## Golden vectors (`specs/vectors/*.json`)
```json
{ "description": "Media packet header, docs/protocol.md §3.1",
  "cases": [
    { "name": "video keyframe first fragment",
      "input": {"stream":0,"flags":3,"sequence":65535,"frameId":4294967295,"timestamp":90000,"fragmentIndex":0,"fragmentCount":2},
      "expected": {"hex":"1003ffffffffffff00015f9000000002"} },
    { "name": "too short", "input": {"hex":"10030000"}, "expected": {"error":"truncated"} }
  ] }
```
Write bytes as lowercase hex with no spaces. Error cases use stable error codes (`truncated`, `bad_version`, `bad_fragment`, `oversize`), which both sides map to their own error enums.
Generate the vectors with a script, then check at least one case by hand, byte by byte, in the PR description.
