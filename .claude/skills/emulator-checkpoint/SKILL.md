---
name: emulator-checkpoint
description: How to boot the Android TV emulator, bridge it to the Mac app (adb forward TCP control + emulator UDP redirect for media), install/launch both apps and collect evidence for checkpoints CP-A..CP-D. Use at checkpoints or when debugging end to end.
---

# Emulator checkpoint

## Environment
```bash
export JAVA_HOME=/opt/homebrew/opt/openjdk@17
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
```
- AVD: `tvcast_atv`, system image `system-images;android-34;android-tv;arm64-v8a`, 1080p TV profile (`tv_1080p`).
- `make emu-up` creates the AVD if it is missing and boots it with `-no-snapshot-save -gpu host`. It waits for `sys.boot_completed`.

## Networking bridge (why it is needed)
The emulator is NATed at 10.0.2.15. mDNS from the TV app does **not** reach the Mac, so checkpoints use manual entry:
```bash
adb forward tcp:47800 tcp:47800            # Mac → 127.0.0.1:47800 → TV control server
adb emu redir add udp:47801:47801          # Mac UDP → 127.0.0.1:47801 → TV media port
```
The TV debug build pins `mediaPort=47801` (BuildConfig `DEBUG_FIXED_MEDIA_PORT`). `make emu-link` does both and is idempotent (`adb forward --remove`, `redir del` first).

## Running
```bash
make emu-up && make tv-install && make emu-link
make mac-app && open build/TVCast.app
# Mac menu → "Connect to…" → 127.0.0.1:47800
```
- The first run on the Mac asks for **Screen Recording** permission (System Settings → Privacy). A human must grant it, so record in the report that it is needed.
- Input on the TV: `adb shell input keyevent KEYCODE_DPAD_CENTER` (or `…_BACK`, `…_DPAD_*`).

## Evidence
```bash
mkdir -p reports/checkpoints/cp-X
adb exec-out screencap -p > reports/checkpoints/cp-X/01-idle.png
adb logcat -d -s TVCast:* > reports/checkpoints/cp-X/tv.log
log show --last 10m --predicate 'subsystem == "dev.tvcast.mac"' > reports/checkpoints/cp-X/mac.log
```
Look at every screenshot yourself (Read the PNG) before marking a step PASS.

## Known emulator limits
- The H.264 decoder is software or host-accelerated, so its latency is higher than on a real TV. Judge smoothness and correctness, not absolute latency.
- Audio goes to the host speakers, and verifying it requires a human ear or a loopback capture.
- UDP loss through the redirect is close to 0. Test packet loss with the debug drop toggle on the TV (`adb shell setprop debug.tvcast.drop 5` = 5 %).
