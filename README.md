# TV Cast

Mirror your Mac screen and sound to an Android TV / Google TV over your home network.
Menu bar icon, pick a TV, and the screen is on the TV with minimal delay.

TV Cast works **offline only**: no cloud, no accounts, no analytics, no update checks. Both apps talk
only to devices on your local network.

- Mirroring only (no extended display).
- Video is H.264 or HEVC, sound is PCM; the TV is found through Bonjour (`_tvcast._tcp`).

## Requirements

| | |
|---|---|
| Mac | macOS 14 or newer, Apple silicon or Intel |
| TV | Android TV / Google TV, Android 9 (API 28) or newer |
| Network | Mac and TV on the same local network (Wi-Fi or Ethernet); wired TV is best |

## Build the installers

You need the toolchains from `CLAUDE.md` (Xcode command line tools, JDK 17, Android SDK).

```
make release                 # both installers into dist/: TVCast-1.0.0.dmg and TVCast-tv-1.0.0.apk
make mac-dmg VERSION=1.0.0   # only build/TVCast-1.0.0.dmg (needs macOS: swift, codesign, hdiutil)
make tv-release              # only tv/app/build/outputs/apk/release/app-release.apk
```

The icons (`mac/Resources/AppIcon.icns`, the TV launcher layers and banner) are committed. To change
the artwork edit `tools/icons/render.py` and run it (needs Pillow).

### Mac signing

The app is **ad-hoc signed** (`codesign --sign -`) and not notarized, because that needs a paid
Apple developer account and an internet round trip. Trade-off: an ad-hoc signature is different for
every build, so macOS asks again for Keychain access to the stored TV pairing token (and for Screen
Recording) after each rebuild. If you rebuild often, create a free self-signed certificate once
(Keychain Access, Certificate Assistant, Create a Certificate, type "Code Signing", name it
`TV Cast Local`) and build with:

```
SIGN_IDENTITY="TV Cast Local" make mac-dmg
```

The signature is then stable across builds and the prompts stay away.

### Android signing

Without configuration the release APK is signed with the Android debug key, which is fine for
sideloading to your own TV. For your own key, create a keystore (keep it out of the repository) and
export:

```
export TVCAST_KEYSTORE=/path/to/tvcast.jks
export TVCAST_KEYSTORE_PASSWORD=...
export TVCAST_KEY_ALIAS=tvcast
export TVCAST_KEY_PASSWORD=...        # optional, defaults to the keystore password
make tv-release
```

Always sign updates with the same key, otherwise Android refuses to update the installed app.

## Install on the Mac

1. Open `TVCast-<version>.dmg` and drag **TV Cast** to **Applications**.
2. The first launch is blocked by Gatekeeper because the app is not notarized. Either:
   - right-click (or Control-click) **TV Cast** in Applications, choose **Open**, then **Open** again; or
   - run `xattr -dr com.apple.quarantine /Applications/TVCast.app` once in Terminal.
3. A TV icon appears in the menu bar. There is no Dock icon.
4. Allow the two permission prompts:
   - **Local Network**, so the Mac can find and reach the TV.
   - **Screen Recording** (System Settings, Privacy & Security, Screen & System Audio Recording).
     macOS asks you to quit and reopen the app after granting it.

## Install on the Android TV

Enable developer options on the TV (Settings, Device Preferences, About, press **Build** seven times),
then turn on **USB debugging** / **Network debugging**.

With `adb` (from the Android platform-tools) on a computer in the same network:

```
adb connect <tv-ip>:5555
adb install -r app-release.apk
adb shell am start -n dev.tvcast.tv/.MainActivity
```

Without `adb`: copy `app-release.apk` to a USB stick, open it with a file manager app on the TV and
allow "install unknown apps" for that file manager when asked. **TV Cast** then appears in the app row.

## First pairing

1. Open **TV Cast** on the TV once. The first time, its screen asks for **Display over other apps**:
   choose **Open Settings** and switch it on for TV Cast (on some TVs it is under Settings, Apps,
   Special app access). This one-time permission lets the Mac open TV Cast on the TV by itself.
2. Click the TV Cast icon in the Mac menu bar. The TV appears in the list; click it.
3. The TV shows a 4-digit PIN. Type it into the Mac and press **Pair**.
4. Choose **Start mirroring**. The picture and sound move to the TV.

You enter the PIN once. The Mac stores a pairing token in the Keychain and later connects without a
PIN. Three wrong PINs in a row close the window; repeated failures make the TV refuse new pairing
for a growing time (30 seconds up to 15 minutes), and force-stopping the TV app clears that.

## Later connects

TV Cast keeps a small service running on the TV (also after a reboot or an update), so it does not
have to be open: pick the TV on the Mac and TV Cast comes to the screen with the picture. Pressing
Home on the TV ends mirroring, and the Mac does not reconnect on its own. Without the **Display over
other apps** permission the Mac shows "Open TV Cast on the TV" instead; open the app and pick the TV
again. The TV has to be on: TV Cast cannot wake a TV from standby.

## Troubleshooting

**The TV is not in the list (mDNS blocked).** Some routers and guest networks block multicast
between devices. Use the manual entry in the menu: type the TV's address as `host:port`, for example
`192.168.1.40:47800` (47800 is the default control port). Find the IP in the TV's network settings.
Also check that the Mac and the TV are on the same subnet and not on a guest or isolated Wi-Fi.

**Black or empty picture, or "permission" error on the Mac.** Grant Screen Recording to TV Cast in
System Settings, Privacy & Security, Screen & System Audio Recording, then quit and reopen the app.
If the entry is already on but nothing works after a rebuild, remove it with the minus button and add
it again (this happens with ad-hoc builds whose signature changed).

**The Mac never finds anything and no Local Network prompt appeared.** Open System Settings, Privacy
& Security, Local Network and switch TV Cast on. If it is missing from the list, quit the app, run
`tccutil reset All dev.tvcast.mac` in Terminal and launch the app again.

**Keychain asks for the password on every connect.** The app signature changed (ad-hoc builds). Choose
**Always Allow**, or build with a stable `SIGN_IDENTITY` as described above.

**Pairing says the PIN is wrong or the TV refuses.** Type the PIN currently shown on the TV. After
repeated failures the TV locks pairing for a while; wait it out or force-stop the TV app.

**The TV stopped appearing on the Mac until TV Cast is opened again.** Some TVs have a vendor task
killer or "memory optimiser" that stops background services. Exclude TV Cast from it (or allow it to
auto-start) in the TV's settings; otherwise open TV Cast once after the TV starts.

**Picking the TV does not open TV Cast.** Check that **Display over other apps** is on for TV Cast
(Settings, Apps, Special app access). If the TV has no such setting, open TV Cast first, then pick
the TV on the Mac.

**Picture stutters.** Prefer Ethernet for the TV and 5 GHz Wi-Fi for the Mac, and choose the
**Low latency** or **Balanced** quality in the menu's Settings.

**No sound.** Check that **Mirror sound** is on in Settings. The menu shows a note if the Mac audio
path stopped during a stream; the picture continues.

## For developers

`CLAUDE.md` describes the architecture, quality gates (`make gate`) and workflow. The wire format is
in `docs/protocol.md`.
