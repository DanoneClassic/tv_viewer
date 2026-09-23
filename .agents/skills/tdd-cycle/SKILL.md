---
name: tdd-cycle
display-name: TDD Cycle
description: Strict red-green-refactor test-driven development cycle with conventional commits. Use for every behaviour-level change in TV Cast.
disable-model-invocation: true
user-invocable: true
---

## TDD Cycle (Red → Green → Refactor)

1. **Red**: Write one failing test that describes the behaviour. Run the narrowest test command to confirm it fails **for the right reason** (not for a compilation or setup error). Commit: `test(<scope>): <behaviour description>`.
2. **Green**: Write the minimum production code to make the test pass. Run the same narrow test command. Commit: `feat(<scope>): <behaviour description>`.
3. **Refactor**: Remove duplication and lower complexity while keeping tests green. If anything changed, commit: `refactor(<scope>): <what changed>`.

## Rules
- One behaviour per cycle. Do not batch multiple behaviours.
- The `test:` commit must come **before** its matching `feat:` commit in history.
- Never weaken, delete, or disable a test to make a build pass. If a test is wrong, fix it in a separate `test:` commit and explain why in the message.
- Tests describe **behaviour** at a public boundary, not implementation details. They must survive refactoring.
- Name tests after behaviour, not methods: `receiverRequestsKeyframeWhenFrameIsLost`, not `testReassembler3`.
- Comments explain *why*. Keep code self-describing.
