---
name: emulator-checkpoint
display-name: Emulator Checkpoint
description: End-to-end checkpoint verification on the Android TV emulator. Use when validating a milestone by running the Mac app against the TV emulator.
disable-model-invocation: true
user-invocable: true
---

## Preparation
1. `make emu-up` — boot the Android TV emulator (AVD `tvcast_atv`), idempotent.
2. `make tv-install` — install and launch the TV app on the emulator.
3. `make emu-link` — `adb forward tcp:47800 tcp:47800` + UDP port redirection.
4. `make mac-app` — build `TVCast.app`. Launch it and connect with manual entry `127.0.0.1:47800`.

## Scenario execution
Follow the checkpoint steps from `docs/plan.md` (CP-A through CP-D).
- After each step, capture:
  - TV screenshot: `adb exec-out screencap -p > reports/checkpoints/<cp>/<nn>-<step>.png`
  - TV logs: `adb logcat -d -s TVCast:* > reports/checkpoints/<cp>/tv.log`
  - Mac logs: `log show --last 5m --predicate 'subsystem == "dev.tvcast.mac"' > reports/checkpoints/<cp>/mac.log`

## Report
Write `reports/checkpoints/<cp>/REPORT.md` containing:
- Table: step | expected | observed | PASS/FAIL | evidence file
- `CHECKPOINT: PASS` or `CHECKPOINT: FAIL` + hypothesis
- Explicitly flag steps requiring human judgment (permissions, audio quality).

## Rules
- Do not fix code during a checkpoint run. Record and report.
- Leave the emulator running unless told otherwise.
