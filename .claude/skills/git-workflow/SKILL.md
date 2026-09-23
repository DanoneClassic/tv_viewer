---
name: git-workflow
description: Branching, commit and merge rules for this repo — one branch per task, conventional commits showing TDD order, --no-ff merges after the gate, checkpoint tags, worktrees for parallel subagents. Use for any git operation.
---

# Git workflow

## Branches
- `main` is always green and releasable. **No direct commits** (the `.claude/hooks/guard-main.sh` hook blocks `git commit` on `main`).
- Name branches after the plan task: `feature/T1.2-media-header-codec`, `fix/T4.4-decoder-stall`, `chore/…`, `docs/…`.
- Branch off an up-to-date `main`. Rebase your own unpublished branch onto `main` when it moves, and never rewrite `main`.

## Commits (Conventional Commits)
```
test(mac-protocol): decode rejects datagrams shorter than 16 bytes
feat(mac-protocol): decode media packet header
refactor(mac-protocol): extract flag parsing (CRAP 18 → 6)
```
Scopes: `mac-domain`, `mac-protocol`, `mac-infra`, `mac-ui`, `mac-app`, `tv-domain`, `tv-protocol`, `tv-transport`, `tv-platform`, `tv-ui`, `tv-app`, `specs`, `tools`, `build`, `docs`.
- A `test:` commit comes before the `feat:` or `fix:` commit for the same behaviour, and the quality-gate verifies this.
- Each commit compiles. A red test commit is allowed and expected to fail at test time, but it must not break the build of *other* targets.
- Keep the subject line ≤ 72 chars, in the imperative mood. The body explains *why* when that is not obvious.
- End commits with the co-author trailer from the session instructions.

## Merge (orchestrator only)
```bash
git checkout feature/T1.2-media-header-codec && make gate
# quality-gate agent → VERDICT: APPROVE
git checkout main && git merge --no-ff feature/T1.2-media-header-codec -m "Merge T1.2: media header codec"
make test && git branch -d feature/T1.2-media-header-codec
```

## Parallel work
- Parallel subagents run in **separate worktrees** (Agent `isolation: "worktree"`), each on its own branch. Two parallel tasks must not edit the same files. `mac/` and `tv/` tasks are naturally disjoint.
- Shared files (`Makefile`, `specs/`, `docs/`) are changed by one task at a time.

## Checkpoints
After an emulator checkpoint passes: `git tag -a cp-A -m "CP-A: pairing + control channel on emulator"`.
