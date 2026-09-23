---
name: git-workflow
display-name: Git Workflow
description: Git branching, commit conventions, and merge rules for TV Cast. Use when creating branches, committing, or reviewing history.
disable-model-invocation: true
user-invocable: true
---

## Branches
- `main` is always green. No direct commits.
- One task = one branch: `feature/<task-id>-<slug>` (e.g., `feature/T1.2-media-header-codec`).
- Also: `fix/…`, `chore/…`, `docs/…`.
- Parallel agents use separate **git worktrees** (`.claude/worktrees/`).

## Conventional Commits
- `test(<scope>): …` — failing or updated test
- `feat(<scope>): …` — production code
- `refactor(<scope>): …` — no behaviour change
- `fix(<scope>): …` — bugfix
- `docs(<scope>): …` — documentation
- `chore(<scope>): …` — build/tooling
- `build(<scope>): …` — build system

Scopes: `mac-domain`, `mac-protocol`, `mac-infra`, `mac-pres`, `tv-domain`, `tv-protocol`, `tv-transport`, `tv-platform`, `tv-pres`, `tools`, `specs`, etc.

## Merge
- Only after `make gate` passes and `quality-gate` approves (`VERDICT: APPROVE`).
- Use `git merge --no-ff`, then delete the branch.
- Checkpoints are annotated tags (`cp-A`, `cp-B`, …) created after emulator verification.

## Pre-commit hook
- `.claude/hooks/guard-main.sh` blocks direct commits to `main`. Create a branch first.
