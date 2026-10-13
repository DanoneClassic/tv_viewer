# Mac check for T4.1–T4.3 (written on Linux, never compiled on macOS)

Merged into `claude/practical-albattani-q59g3s` as Linux-verified, Mac-unverified code. Domain and protocol parts pass 229 tests on Linux; the ScreenCaptureKit / VideoToolbox / Network adapters were only syntax-checked (`swiftc -parse`).

1. `make test-mac arch crap` — most likely compile errors:
   - `SCKScreenSource.swift:28` (`SCShareableContent` not Sendable), `:37`, `:43`, `:81`
   - `SCKCaptureMapping.swift:34-35` (`CGColorSpace.itur_709`, `preservesAspectRatio`), `:63` (`[[SCStreamFrameInfo: Any]]` cast)
   - `VTH264Encoder.swift:28` (`VTCompressionSessionCreate` labels), `:60` (`outputHandler` may need `@Sendable`), `:91`
   - `VTSampleReader.swift:30`, `:50`, `:61` (`CMVideoFormatDescriptionGetH264ParameterSetAtIndex` labels)
   - `UDPMediaSender.swift:53` (`batch`), `:60` (`onCancel`)
   - tests: `SCKCaptureMappingTests.swift:32` (`unsafeBitCast` of attachments), `:98` (`.invalid` PTS)
2. `SCKScreenSourceTests` need Screen Recording granted to the test runner (otherwise skipped, which the gate forbids). Expect a first 420v 640×360 frame; `stop()` twice is safe.
3. `VTH264EncoderTests`: if low-latency RC rejects a required property (`VTEncoderConfiguration.swift:148-157`, -12900), move the keyframe-interval keys to best effort. If a 320×180 session is refused, raise the test size to 640×360. If `encode` hangs, the encoder is holding frames.
4. `UDPMediaSenderTests`: confirm `cancel()` always completes the pending `.contentProcessed` send (no hang); check what ECONNREFUSED does to a connected UDP `NWConnection`.
5. Under load, if capture drops frames, raise `queueDepth` (`CaptureConfiguration.swift:33`) from 3 to 4–5 (one surface is kept for keyframe redelivery).
6. Then the mutation run (`make mutation-mac`) only at the end of development (user rule).

Known gap: Bonjour-discovered TVs fail with `.mirroring` (no UDP host) — task T4.6. Manual `host:port` and the emulator work.

# Mac check for T4.5 (Mac side: feedback loop and auto-start; branch `feature/T4.5-mac-feedback`)

Domain parts pass 242 tests on Linux (CastDomain, CastProtocol minus PairingProof, pure infra files). The CoreGraphics adapter and the composition root were only syntax-checked (`swiftc -parse`).

1. `make test-mac arch crap` — the only new Mac-only code:
   - `MainCaptureDisplay.swift:11-12` (`CGDisplayCopyDisplayMode` → `CGDisplayMode?`, `pixelWidth`/`pixelHeight` as `Int`).
   - `MainCaptureDisplayTests.swift:8` (`CGDisplayIsActive` returns `boolean_t`; the `.enabled(if:)` trait skips a headless runner, which the gate forbids, so run it with a display attached), `:16-17` (`CGDisplayPixelsWide/High` return `Int`).
   - `Composition.swift:26-31` (new `autoStart:` argument of `SessionDriver.init`).
2. End to end on the emulator (`make emu-up emu-link tv-install`, then the app): picking the TV must start mirroring without any other click (HELLO_ACK ok or a successful PIN → STREAM_START at once). The stream is planned from the main display's backing pixels, capped by the TV display (Retina 3024×1964 on a 1080p TV → 1662×1080, lowLatency 12 Mbps).
3. With simulated loss on the TV, RECEIVER_REPORTs with loss > 2 % or lateFrames > 0 must produce STREAM_RECONFIGURE (×0.8, floor 2 Mbps) and a VT bitrate update without a new `VTCompressionSession` (`MirroringRunner.swift:27,59-62` → `MirroringPipeline.setBitrate`); after 3 clean reports +1 Mbps up to 12 Mbps. KEYFRAME_REQUEST → the next frame is an IDR (already wired in T4.3, `MirroringRunner.swift:24`).
4. If the Mac has no display mode (`MainCaptureDisplay` returns nil) or the TV offers no h264, the session fails with `failure.mirroring` right after connecting (`StreamAutoStart.swift:18-22`, `SenderSession.swift` `live` → `.mirroringFailed`).

## Gate notes for T4.5 (fix during the Mac check)
- `MainCaptureDisplayTests.swift:16-17` cannot fail for a points-instead-of-pixels bug on Retina: assert `width == CGDisplayPixelsWide(main) * Int(NSScreen.main!.backingScaleFactor)` (same for height).
- Same file `:8`: the `.enabled(if:)` trait skips on a headless runner; run with a display attached.
- Line refs above: KEYFRAME_REQUEST is `MirroringRunner.swift:25`, `setBitrate` is `:64-70`.
- Product gap (M6): no UI action resubmits `start`, so after a TV-side `STREAM_STOP` the user can only disconnect.

# Mac check for T4.6 (media host for Bonjour-discovered TVs; branch `feature/T4.6-media-host`)

Domain parts pass 248 tests on Linux (CastDomain, CastProtocol minus PairingProof, MediaDestination). The Network.framework code and the Mac-only tests were only syntax-checked (`swiftc -parse`).

Design: `ControlConnection.resolvedPeer() -> PeerAddress?` (domain port). `PeerAddress` carries the host text plus the adapter's own `NWEndpoint.Host` (opaque `native`), so an IPv6 link-local scope (`fe80::1%en0`) is never round-tripped through a string. `MediaHostSelection.choose` (domain): resolved peer, else the manual endpoint's host, else `receiverNotResolved` (session fails with `failure.mirroring`). No IPv4-over-IPv6 preference: the connection already settled on one address (connection racing), media follows the same path. `MirroringFactory.makeStream` now takes `host: PeerAddress` instead of the endpoint.

1. `make test-mac arch crap` — the only new Mac-only code:
   - `PeerAddress+Network.swift` (`NWEndpoint.Host.debugDescription` as the host text; confirm it prints `fe80::1%lo0` with the scope, and `PeerAddressNetworkTests` equality `PeerAddress(host).networkHost == host`).
   - `NWControlChannel.swift` `capturePeer(in:)`: pattern `case .hostPort(let host, _)? = connection.currentPath?.remoteEndpoint`, run on `queue` in `stateUpdateHandler` on `.ready` before `connected` is emitted; `resolvedPeer()` reads a lock-protected field. New `NWControlChannelTests`: peer known once `.connected` arrived, nil before start.
   - `NWControlConnectorTests`: `resolvedPeer()?.host == "127.0.0.1"` after `.connectionEstablished`, and `nil` after a refused connection (the peer is captured only on `.ready`).
   - `UDPMediaSender.init(host: NWEndpoint.Host, port:)` (existing tests pass string literals, which still compile).
   - `MacMirroringFactoryTests` (rewritten: host pipeline, invalid port 0 refused).
2. End to end: `make emu-up emu-link tv-install`, pick the TV from the menu bar list (Bonjour, not manual): mirroring must start (no `failure.mirroring`). Check with `log stream --predicate 'subsystem == "dev.tvcast"'` or Wireshark that the UDP goes to the address of the control connection.
3. Real TV on Wi-Fi: if Bonjour resolves to an IPv6 link-local address, UDP must still reach it (scope kept). If `currentPath?.remoteEndpoint` at `.ready` is not `.hostPort` for a service connection on some macOS version, log `connection.currentPath?.remoteEndpoint` and fall back to resolving the service through `NWBrowser` results.

Known gap closed: Bonjour-discovered TVs failed with `.mirroring` (no UDP host).

# Mac check for T5.1 (system audio as 5 ms PCM packets; branch `feature/T5.1-pcm-audio`)

CP-B was deferred: the Mac side was written and tested on Linux only. 299 tests pass there (CastDomain, CastProtocol minus PairingProof, the pure CastInfrastructure files `H264VideoPacketizer`, `MediaDestination`, `PCMAudioPacketizer`, `PlanarAudio`). The ScreenCaptureKit/CoreMedia files and their tests were only syntax-checked (`swiftc -parse`).

Design: `PCMConverter` (Float → S16, rule pinned by `specs/vectors/pcm_convert.json`: clip to [-1,1], ×32767, round half away from zero, NaN → 0, so -1.0 → -32767), `AudioChunker` (re-blocks to 240 frames with a running sample index; start within 10 ms of the count = noise, hole 10..100 ms = silence fill, overlap 10..100 ms = trimmed, further = restart) and `AudioPacketizer` (strm=1, flags 0, own sequence/frameId, timestamp = sample index from the first buffer's PTS) are in CastProtocol. `AudioSink` (newest 8 buffers win), `AudioPipeline` (capture → packetize → send, never closes the shared sender), `AudioMirroringStream` (video + audio side by side; an audio failure does not stop the video) are in CastDomain. `StreamAutoStart` now offers `{"codec":"pcm","sampleRate":48000,"channels":2}` when the TV lists `pcm`. `MacMirroringFactory` adds `SCKAudioSource` (its own `SCStream`, so audio never waits behind video) for an offered, supported audio config; both paths share one `UDPMediaSender`.

1. `make test-mac arch crap` — the only new Mac-only code:
   - `SCKAudioMapping.swift`: `SCStreamConfiguration` properties `capturesAudio`, `sampleRate`, `channelCount`, `excludesCurrentProcessAudio`; `CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer` two-step call (size, then fill) with `kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment`; `UnsafeMutableAudioBufferListPointer(list).map`.
   - `SCKAudioMappingTests.swift`: the synthetic `audioSample(...)` builder (`CMAudioFormatDescriptionCreate`, `CMBlockBufferCreateWithMemoryBlock` + `CMBlockBufferReplaceDataBytes`, `CMAudioSampleBufferCreateReadyWithPacketDescriptions`). If the planar/interleaved extraction tests fail only because of the builder, fix the builder, not the mapping. The `.invalid` PTS test relies on `CMTime.invalid` having timescale 0.
   - `SCKAudioSource.swift` / `SCKAudioSourceTests.swift` (skipped without the Screen Recording permission; the gate forbids skipped tests, so run it with the permission granted).
   - `MacMirroringFactoryTests.swift` (`stream is AudioMirroringStream`).
   - Name clash to watch: `CastDomain.AudioConfig` vs `CastProtocol.AudioConfig` (the factory spells out `CastDomain.AudioConfig`).
2. Audio-only `SCStream`: the stream is created with a 2x2 px, 1 fps picture and only an `.audio` output. If macOS logs a flood of "stream output NOT found. Dropping frame", or rejects 2x2, register a no-op `.screen` output, or raise the size (try 16x16).
3. End to end on the emulator (`make emu-up emu-link tv-install`, then the app): play music on the Mac, pick the TV. `STREAM_START` must carry the audio object (not `null`), the UDP stream must show strm=1 packets of exactly 976 bytes (16 header + 960 payload) every 5 ms, `sequence` +1 per packet, `timestamp` +240 per packet. Wireshark filter: `udp.port == <mediaPort> && udp[0] & 0x0f == 1`.
4. Silence: with nothing playing, ScreenCaptureKit may deliver no audio buffers at all or buffers of zeros. If it delivers nothing, the packet stream pauses and the next buffer lands a hole after the count: a hole up to 100 ms is filled with silence packets, a longer one restarts the index (jump in `timestamp`). Check that the TV recovers from such a jump without a click or a stuck buffer (receiver rule: depth > 120 ms is trimmed; underrun plays silence).
5. Clipping and level: play a full-scale sine (0 dBFS) and a loud clipped track; the TV must not wrap around (no crackle from sign overflow). The converter never produces -32768.
6. Independence from video: start a heavy screen (4K, lots of motion) and watch that audio packets keep their 5 ms cadence while the encoder is busy. Pause the TV's video surface (background the TV app): audio must keep playing.
7. Failure policy: revoke the audio capture mid-stream (or kill `coreaudiod`): the video must keep running without sound (`AudioMirroringStream` swallows the audio failure by design). Decide whether a visible notice is wanted (M6).
8. `excludesCurrentProcessAudio = true`: a sound made by TV Cast itself must not be mirrored. Everything else, including other apps, is.
9. Latency: CP-C measures A/V sync with the click-track test page; expect the audio path (SCK buffers of 10-20 ms + 5 ms packets) to be well inside the ±80 ms budget. If the audio is early or late relative to the video, the capture clocks differ: audio timestamps are sample indexes from the first audio buffer, video timestamps are 90 kHz from the first frame (docs/protocol.md §3.1), so the receiver aligns them only by arrival time.

Specification gaps: the conversion rule, the first-timestamp-0 rule and the 100 ms silence-fill / restart policy are now in docs/protocol.md §3.3 (conversion pinned by `specs/vectors/pcm_convert.json`). Still missing: a Gherkin scenario or vector for the sender's audio header and chunker (10 ms tolerance, overlap trim, restart beyond 100 ms). Optional speed-up if the Mac profile shows it: `PCMConverter.swift:23-27` appends 2 bytes per sample.

# Mac check for T6.1 (menu, settings, launch at login; branch `feature/T6.1-mac-menu`)

CP-C was deferred: written and tested on Linux only (374 tests: CastDomain, CastProtocol minus PairingProof, CastPresentation without `MenuBarView.swift`, `UserDefaultsPreferencesStore`). SwiftUI, CoreGraphics and ServiceManagement files were only syntax-checked (`swiftc -parse`).

Design: every decision is in the domain or a view model, the views only render. `StreamSettings` (profile, sound on/off, display id) is one lock-protected object shared by the menu (`SettingsViewModel`) and the stream planner (`StreamAutoStart(settings:display:)`), saved through `PreferencesStore` (`UserDefaultsPreferencesStore`). `PreferredCaptureDisplay` answers both "what size is the stream planned from" and "which display id is captured" from the same settings, and falls back to the main display when the chosen one is unplugged. `SenderEvent.startMirroringRequested` is turned by `SessionDriver` into a planned `startRequested` (only on a `ready` link). A lost audio path travels `AudioMirroringStream.notices` -> `MirroringRunner` -> `SenderEvent.audioFailed` -> `SenderEffect.reportAudioFailure` -> `MenuBarViewModel.audioLost`. Settings apply to the next stream, not to a running one.

1. `make test-mac arch crap` (Mac-only code, in order):
   - `SystemDisplayList.swift` / `SystemDisplayListTests`: `CGGetActiveDisplayList`, main display first, sizes in backing pixels (must equal `MainCaptureDisplay().pixelSize()`).
   - `SMAppLaunchAtLogin.swift` / `SMAppLaunchAtLoginTests`: `SMAppService.Status` mapping only. The real register/unregister is not unit-tested (it would change the login items of the machine running the tests).
   - `MacMirroringFactory(display:)`: `CaptureConfiguration(for:displayId:)` now gets the chosen display id; `SCKScreenSource` already resolves it with `display(among:main:)`.
   - `UserDefaultsPreferencesStoreTests` also run on the Mac against a throw-away suite.
   - `MenuBarView.swift` compiles under Swift 6 (the settings use check-mark rows built from `Button`, no `Binding(get:set:)`, to stay clear of Sendable-closure issues; if the compiler still objects to `action: viewModel.startMirroring`, wrap it in a closure like the other buttons).
   - `layers.toml`: `ServiceManagement` added to the infrastructure layer's allowed imports.
2. Look at the menu (dark, calm, nothing blinking):
   - Idle: header "Displays" (ru "Экраны") with the TVs as `tv` rows; with no TV, a small spinner next to "Looking for TVs on your network..."; below, a quiet "Add TV..." line. Tapping it opens the address field with Connect and Cancel; a bad address keeps it open with the red hint, a good one closes it and connects.
   - Connecting: `tv` symbol, "Connecting to X...", spinner, Cancel.
   - PIN prompt: the button on the left now says Cancel.
   - Connected (no stream): "Connected to X", a prominent "Start mirroring" button and a plain "Disconnect".
   - Streaming: `tv.fill`, "Mirroring to X", a green check mark at the right, and a single "Stop" button.
   - Failure: warning triangle plus the message and OK.
3. Product gap (a): on the TV, stop the stream (back key or the TV app's own stop). The menu must fall back to "Connected to X" with "Start mirroring"; pressing it must restart the picture and sound on the same connection (STREAM_START again, new STREAM_STARTED).
4. Product gap (b): during a stream, break the audio path (revoke Screen Recording audio is not possible mid-stream; use `sudo killall coreaudiod`, or unplug/change the output device). The picture must continue and the menu must show the note with a `speaker.slash` symbol, "The sound stopped. The picture continues." The note disappears when the stream stops or restarts. If nothing ever appears, check that `AudioPipeline` really throws when `SCStream` reports the audio stop; the notice fires on any uncancelled end of `AudioPipeline.run()`.
5. Settings (gear row "Settings", click to unfold):
   - Quality rows: Low latency (default), Balanced, Best quality, with a check on the current one. Quit and relaunch: the choice must survive (`defaults read <bundle id>` shows `stream.profile`, `stream.audioEnabled`, `stream.displayId`). A new connection with Best quality must negotiate 3840x2160 max / 30 fps / 35 Mbit/s on a 4K TV (watch STREAM_START on the wire).
   - "Mirror sound" off: the next STREAM_START must carry `audio: null` and the TV must stay silent; on again: PCM comes back.
   - "Mac display": shown only with two or more displays. Pick the external one: the TV must show that display, at that display's aspect ratio (the stream is planned from its size). Unplug it while it is chosen: the next stream falls back to the main display, no failure. Choosing the main display again stores "no choice" (it keeps following the system's main display).
   - "Open at login": switch it on, then look in System Settings, General, Login Items. From a bundle outside /Applications macOS may leave it "waiting for approval": the row must snap back to off and show the red hint. This only works in the bundled app (`make mac-app`), not under `swift run`.
   - The caption "Changes apply the next time mirroring starts." is always shown under the rows; changes never touch a running stream.
6. Visual polish to judge by eye: row spacing (14 pt between blocks, 10 pt inside), whether the 300 pt width fits the Russian strings ("Минимальная задержка", the long login hint), and whether the gear row reads as secondary next to "Quit TV Cast". The "Displays" header follows the plan's wording for the TV list; if it was meant as the Mac display section, rename `menu.devices` back to "TVs"/"Телевизоры" and give the Mac display rows the "Displays" title instead.

Known limits: display rows say "Display N (WxH)", not the monitor's name (`NSScreen.localizedName` would need AppKit and the main actor in the adapter). "Stop" ends the whole session (BYE), as there is no sender-side STREAM_STOP in the protocol; use "Start mirroring" to come back after the TV stops it. The Gherkin features do not yet cover start-on-demand, the audio notice or the settings (spec gap).

## Gate notes for T6.1 (fix during the Mac check)
- First Mac compile: also `SystemDisplayList.swift`, `SMAppLaunchAtLogin.swift`, `MenuBarView.swift`.
- `SMAppLaunchAtLogin.swift:20`: `setEnabled(false)` while `.requiresApproval` returns early and never unregisters the pending item.
- `SettingsViewModel` reads `isEnabled` only at init/after a change; refresh on appear to catch changes made in System Settings.
- `PreferredCaptureDisplay.pixelSize()` and `captureDisplayId()` read settings separately; a hot-plug between them can disagree — consider one snapshot.
- `SystemDisplayListTests.swift:9` skips without a display; run with one attached.

## T6.3 localization (check on the Mac)
1. `Localizable.stringsdict` is only parsed on Linux, never resolved. In the bundled app (`make mac-app`) enter a wrong PIN and look at "attempts left" in both languages: en "2 attempts left" / "1 attempt left"; ru "Осталось 3 попытки", "Осталось 2 попытки", "Осталась 1 попытка" (switch with System Settings, General, Language, or `-AppleLanguages (ru)`). Check that `bundle.sh` copies the `.stringsdict` files next to `Localizable.strings` and that `L10n.string("pin.attempts", n)` (an `Int`, `%ld`) picks the plural form.
2. `settings.display.*` now use `%ld`; confirm "Display 2 (2560×1440)" renders with real sizes.
3. Wording changes in ru: "Добавить телевизор…" (was "ТВ"), "Трансляция на %@" (was "Экран на %@"). Terminology: ru "телевизор" and "трансляция" everywhere, "Связать" for pairing on both sides. Check that the longer strings fit the 300 pt menu width.
4. "Displays" (`menu.devices`) still names the TV list; see item 6 of the T6.1 list.

## Packaging checks for T7.4 (run on the Mac; the scripts cannot run on Linux)
1. `make mac-app VERSION=0.1.0`: `PlistBuddy`, `plutil -lint`, `python3 -m tools.packaging check-plist` and `codesign --verify --strict` must all pass. `mac/Resources/Info.plist` replaces the old heredoc, so check that `Contents/Info.plist` has the stamped version and that LSUIElement, NSLocalNetworkUsageDescription, NSBonjourServices and NSScreenCaptureUsageDescription are present.
2. `make mac-dmg VERSION=0.1.0`: `build/TVCast-0.1.0.dmg` is created, `hdiutil verify` passes, mounting shows TVCast.app plus the Applications link.
3. Install from the dmg into /Applications, then follow README "Install on the Mac": right-click Open (or `xattr -dr com.apple.quarantine`), Local Network and Screen Recording prompts, menu bar icon without Dock icon, TV discovered by Bonjour.
4. Signature trade-off: rebuild twice with the default ad-hoc identity and note whether the Keychain prompt returns. Then create the self-signed "TV Cast Local" certificate, build with `SIGN_IDENTITY="TV Cast Local"` and check the prompt stays away after a rebuild (choose Always Allow once). If the README advice is wrong, fix it.
5. `tccutil reset All dev.tvcast.mac` from the README troubleshooting works and the prompts come back.
6. TV side: `make tv-release` output installs with `adb install -r` and `adb shell am start -n dev.tvcast.tv/.MainActivity` starts it (check on the emulator or a real TV).

## T7.1 latency metrics (Mac side, check on the Mac)
1. `MenuBarView.swift` is uncompiled on Linux: the new caption (`Text(verbatim:)` with `.font(.caption)` and `.secondary`) under the "Mirroring to ..." row must compile and look quiet.
2. Stream to the TV: after about a second the caption appears, en "Round trip ~12 ms", ru "Отклик ~12 мс" (value is the smoothed RTT, EWMA 1/8). Stop or let the TV stop the stream: the caption disappears. Check the width fits in 300 pt in ru.
3. `SenderWireMapping` now maps PONG to `.pongReceived(t:)`; the interop test `ReceiverCliInteropTests` has no PONG-from-TV case, so confirm on a real TV that the caption updates (the TV must answer our PING with PONG{t}).
4. Compare the Mac RTT with the TV debug HUD RTT (long press DPAD center); they should agree within a few ms.

# Mac check for T7.3 (resilience, Mac side; branch `feature/T7.3-mac-resilience`)

CP-D was deferred: written and tested on Linux only (482 tests after merging the T7.3 base with T7.1 round trip: CastDomain, CastProtocol minus PairingProof, CastPresentation without `MenuBarView.swift`, the pure CastInfrastructure files). AppKit, Network and SwiftUI files were only syntax-checked (`swiftc -parse`).

Design: every decision is in CastDomain. `ReconnectPolicy` (0.5, 1, 2, 4, 8 s, then every 10 s, attempts due within 2 min of the loss; which losses retry) and `Reconnection` (the `SenderState.reconnecting` payload: TV, wasStreaming, phase `waiting/connecting/handshaking/asleep`, failed attempts, the failure shown if it gives up). `SenderSession` enters `reconnecting` from `ready`/`streaming` only for a trusted TV (a token in the Keychain) on heartbeat timeout, a dropped connection, a network change or a TV BYE other than busy/version_mismatch/pairing_failed. A retry HELLO always carries the token; `pairing_required` ends it idle with BYE user (no PIN prompt), version mismatch / BYE pairing_failed end it with that failure, BYE busy/user/timeout/protocol_error is a failed attempt. `StreamAutoStart` resumes the stream after a retry only if it was streaming. `NetworkChangeDetector` (1 s debounce, first path is the baseline, unsatisfied paths compare equal, interface order matters) runs inside the session on `networkPathUpdated` + `tick`; a settled change drops a live session (BYE user, close) into the retry loop, restarts a running retry's back-off (same window) and always emits `restartDiscovery`, on which `MenuBarViewModel` restarts the browser and clears the discovered list. Adapters: `WorkspacePowerEvents` (NSWorkspace willSleep/didWake), `PathMonitorEvents` (NWPathMonitor, every update passed on), `BonjourDeviceBrowser` now makes a new NWBrowser per `start()`. `layers.toml`: `AppKit` allowed in infrastructure.

1. `make test-mac arch crap` (Mac-only code, in order):
   - `WorkspacePowerEvents.swift`: the `@MainActor init` reads `NSWorkspace.shared.notificationCenter` and both notification names. Observer tokens are wrapped in an `@unchecked Sendable` box for `onTermination`. `SessionDriver` cancels its relay tasks in `deinit`, which ends the streams and removes the observers.
   - Specs: `specs/features/session/sender_reconnect.feature` (schedule, losses, attempt answers, sleep/wake, 1 s debounce) runs through `ExamplesTable` in `ReconnectPolicyTests`, `SenderSessionRetryAttemptTests`, `SenderSessionSleepTests` and `NetworkChangeDetectorTests`; the heartbeat outline in `sender_session.feature` now has a `tv` column (unpaired fails, paired reconnects).
   - With the round-trip caption (T7.1): no caption while "Reconnecting…"; after a successful retry it starts from scratch (a new `LiveLink` has a fresh `RoundTripEstimator`).
   - `PathMonitorEvents.swift`: `NWPathMonitor` captured in `onTermination` (needs Sendable; it is in the macOS 14 SDK), `availableInterfaces.map(\.name)`.
   - `BonjourDeviceBrowser.swift`: one `NWBrowser` per `start()`, previous one cancelled; `BrowseRun` holds each run's translator. Existing `BonjourDeviceBrowserTests` plus the new `aStoppedBrowserFindsAReceiverWhenStartedAgain`.
   - `SystemEventAdapterTests.swift`: posts the workspace notifications itself (no real sleep), and waits for the first NWPathMonitor update.
   - `SessionDriver.init` gained `power:` and `network:`; `Composition.swift` passes the two adapters. `MenuBarView.swift` has the new `.reconnecting` case ("Reconnecting to X…" with a spinner and Cancel).
2. Sleep: stream to the TV (emulator or real TV), then `pmset sleepnow`. The TV must leave the stream at once (BYE user, back to its idle screen, no 3 s wait). Check with `log stream` or Wireshark that BYE `{"reason":"user"}` really leaves before the Mac sleeps; if the willSleep notification comes too late for the send, consider `IORegisterForSystemPower` (it can delay sleep until acknowledged). Wake the Mac: within about 0.5 s after the network is back the menu says "Reconnecting to X…", then the picture and sound return without a PIN and without a click. Sleep while only connected (TV had stopped the stream): no reconnect on wake.
3. Wi-Fi toggle while streaming: turn Wi-Fi off. About 1 s later (debounce) the menu shows "Reconnecting to X…", capture stops. Turn Wi-Fi on within 2 minutes: the retry tries again 0.5 s after the new path settles and streaming resumes by itself. Leave it off for more than 2 minutes: the menu shows "Could not reach the TV." (the connection failure), no endless retry. Cancel during "Reconnecting…" must stop at once and show the TV list.
4. Switching networks: with Ethernet and Wi-Fi both up, unplug Ethernet (or switch SSID to one where the TV is): the session is dropped at once, the TV list empties and fills again (Bonjour restarted), and a TV picked from Bonjour is retried by its service name, so a new IP address works. If the old session is still held by the TV, an attempt may be parked and answered BYE busy; that counts as a failed attempt and the next one (1, 2 s later) gets in once the TV's 3 s heartbeat ends. Watch for VPN or AWDL interfaces (`utun*`, `awdl0`) appearing in `availableInterfaces` and causing false "changes"; if they do, filter them in `PathMonitorEvents` (or in `NetworkPath`).
5. TV app backgrounded (press Home on the TV while streaming): the TV sends BYE user; the menu shows "Reconnecting to X…" instead of going idle. Bring the TV app back within 2 minutes: streaming resumes without a PIN. Leave it in the background: after 2 minutes the menu is idle (no failure message, the TV left on purpose).
6. Never a PIN from a retry: remove the pairing on the TV (clear its app data) while connected, then break the connection (Wi-Fi toggle). The retry must end quietly (menu idle, the TV leaves its PIN screen at once because of BYE user); only a click on the TV in the list asks for a PIN.
7. User actions cancel: during "Reconnecting…", Cancel, picking another TV and Quit must stop the retry immediately (no further connection attempts in Wireshark).
8. Russian: "Переподключение к X…" fits the 300 pt menu.

# Mac check for M8 field fixes (T8.1, T8.3–T8.7 Mac parts; branch `feature/M8-mac-field-fixes`)

Written and tested on Linux only (551 tests: CastDomain, CastProtocol minus PairingProof/ControlFrameCodecTests, CastPresentation without the SwiftUI files, the pure CastInfrastructure files plus `SenderWireMapping`). The Network/OSLog/VideoToolbox/CoreGraphics/SwiftUI files below were only syntax-checked (`swiftc -parse`). Run `make test-mac arch crap` first; compile risks are listed per item.

## T8.6 stale "connected" / no recovery

Root causes found in the wiring (the control channel itself was fine: `.waiting`, `.failed`, EOF and read errors already end in `disconnected`, and a TV BYE reaches the session):
- A retry attempt could stay in `reconnecting(connecting)` forever. Attempts go to the TV's Bonjour name; while the TV app is closed the name does not resolve, NWConnection sits in `preparing` without an error, and TCP's 5 s `connectionTimeout` does not cover Bonjour resolution. The session had no timer for that phase. Now an attempt not connected after 5 s is closed and the next one is scheduled (`SenderSession+Reconnecting.swift`, `attemptConnecting`).
- App Nap: a menu bar app with no window is napped, its 500 ms tick (heartbeat, PING, retry timers) is throttled. `ProcessActivityAssertion` (`userInitiated`, `latencyCritical`, `idleSystemSleepDisabled`) is now held while connected, streaming and retrying (`ActivityHold`), not while idle, failed or asleep.
- ADR-007: BYE user from the TV (Home pressed) is a choice: the Mac goes idle, no retry. A user connect answered BYE user before HELLO_ACK shows "Open TV Cast on the TV" / "Откройте TV Cast на телевизоре".

Log: every session update that did something is one line under subsystem `dev.tvcast.mac`, category `session` (`OSLogSessionLog`, case names only, never tokens, PINs, proofs or addresses). Transitions are `notice`, keepalive lines (PING/PONG/RTT/receiver reports without a state change) are `debug`.

```
log stream --predicate 'subsystem == "dev.tvcast.mac"'                 # transitions
log stream --level debug --predicate 'subsystem == "dev.tvcast.mac"'   # plus keepalive
log show --last 10m --predicate 'subsystem == "dev.tvcast.mac"'        # after the fact
```

Reproduce and expect:
1. Link drop: stream to a paired TV, then unplug the TV's network (or switch its Wi-Fi off). Within about 3.5 s:
   `tick: streaming -> reconnecting(waiting) [stopMirroring, closeConnection]` (heartbeat), then every attempt
   `tick: reconnecting(waiting) -> reconnecting(connecting) [openConnection]` and either `connectionFailed: reconnecting(connecting) -> reconnecting(waiting) []` or, if the name never resolves, `tick: reconnecting(connecting) -> reconnecting(waiting) [closeConnection]` 5 s later. Put the network back within 2 min:
   `connectionEstablished: reconnecting(connecting) -> reconnecting(handshaking) [sendHello]`, `helloAckReceived: reconnecting(handshaking) -> ready []`, `startRequested: ready -> streaming [sendStreamStart]`, `streamStartedReceived: streaming -> streaming [startMirroring]`. The menu said "Reconnecting to X…" the whole time and streams again without a click. Wireshark: the retry HELLO has `"intent":"reconnect"`.
2. TCP reset (kill the TV app with `adb shell am force-stop dev.tvcast.tv`): `disconnected: streaming -> reconnecting(waiting) [stopMirroring]`, then as above once the app is started again.
3. TV Home while streaming: `byeReceived(user): streaming -> idle [stopMirroring, closeConnection]`, the menu shows the TV list at once, no retry lines follow.
4. User connect to a TV whose app is closed (and cannot come forward, ADR-007): `byeReceived(user): handshaking -> failed(tvAppNotOpen) [closeConnection, reportFailure(tvAppNotOpen)]`, the menu shows "Open TV Cast on the TV" with Dismiss. Wireshark: that HELLO has `"intent":"user"`.
5. Leave the TV away for more than 2 min: the last line ends in `failed(timeout)` or `failed(connection)`, never stuck in `reconnecting(...)`. If a field log ever shows `reconnecting(connecting)` for more than 5 s, the tick is not arriving: check `pmset -g assertions` shows "Mirroring the screen to a TV" (PreventUserIdleSystemSleep) while connected, streaming or retrying, and nothing while idle.
6. Mac checks: `OSLogSessionLogTests` reads the line back through `OSLogStore(scope: .currentProcessIdentifier)` (needs macOS 12+; if the store is empty under `swift test`, check entitlements, the line must still appear in `log stream`). `ProcessActivityAssertionTests` holds a real activity.

## T8.4 HELLO intent (Mac part)
1. `SenderWireMapping` maps `HelloIntent` (domain) to `CastProtocol.HelloIntent`; HELLO always carries `intent` now. Vectors: `specs/vectors/hello_intent.json` (Mac test `HelloIntentVectorTests`). They are not in `control_frames.json` yet, because the TV vector test re-encodes HELLO and compares all fields; move them there once the TV decodes `intent` (TV part of T8.4).
2. `ControlFrameCodecTests` (excluded on Linux) must still pass: existing HELLO vectors have no `intent` and decode with `intent == nil`.

## T8.5 Mac
1. Keyframe every 10 s: `VTEncoderConfigurationTests` / `VTH264EncoderTests` still pass; on a static screen Wireshark shows a large IDR burst every 10 s instead of every 2 s.
2. App Nap: Activity Monitor, column "App Nap" (or `pmset -g assertions`): "No" while connected, streaming and "Reconnecting…"; back to "Yes" after Stop or Disconnect.

## T8.3 Mac colour
1. `VTH264EncoderColourTests` (real VideoToolbox): the first SPS parsed by `SequenceParameterSet` has `video_full_range_flag = 0` and colour 1/1/1, also for a buffer tagged BT.601. If it fails without the tagging, keep `PixelBufferColour.tagBT709`; if VideoToolbox ignores buffer tags and still writes 1/1/1 from the session properties, the tagging is harmless.
2. Capture is 420v (video range, `CaptureConfiguration.pixelFormat`); SCK also gets `colorMatrix` and `colorSpaceName` BT.709 (unchanged).
3. On the TV: blacks are black, not grey (compare a black window against the TV's own black border).

## T8.1 menu hover
1. `MenuRowButtonStyle.swift` is new SwiftUI (not compiled on Linux). TV rows, Add TV…, Settings, the settings check rows, Cancel and Quit: on hover an accent rounded selection (radius 4, reaching 6 pt into the margin so the text does not move), white text and SF Symbol; secondary rows (Quit) are secondary again when the pointer leaves. A pressed row is highlighted too. Disabled rows never highlight.
2. Compile risk: `.modifier(SelectedLabel…)` with an `if`/`else` body; `@Environment(\.isEnabled)` in a ButtonStyle body view.

## T8.7 Match TV display mode
Design: `DisplayModeChooser` (pure, `specs/features/sender/display_mode_match.feature`), `DisplayModeMatcher` (switch once per stream, restore once), `StreamAutoStart` matches before negotiating when `matchTV` is on, `SessionDriver` restores whenever the session is neither streaming nor retrying and the update does not start a stream again, Quit restores before terminate. Adapter `CGDisplayModes` (`CGDisplayCopyAllDisplayModes` with `kCGDisplayShowDuplicateLowResolutionModes`, usable-for-GUI only, `CGBeginDisplayConfiguration` / `CGConfigureDisplayWithDisplayMode` / `CGCompleteDisplayConfiguration(.forAppOnly)`, restore with `CGRestorePermanentDisplayConfiguration`). No settle wait (docs/architecture.md).
1. Compile risks: `CGDisplayMode.isUsableForDesktopGUI()` (method), `[kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary`, `CGDisplayConfigRef?` with `CGBeginDisplayConfiguration(&config)`. `CGDisplayModesTests` is skipped (visibly) on a headless Mac; it only switches to the current mode.
2. 16:10 MacBook → 16:9 TV: with "Match TV resolution" on (default), start a stream: the Mac screen blinks once into a 16:9 mode and the TV picture fills the screen, no bars. With it off: the Mac keeps its mode, the TV letterboxes.
3. Which mode: the largest pixel size not above min(TV, profile) first; between modes with the same pixels the larger desktop (for a 1080p TV and lowLatency: 1920×1080 at 1x, not "looks like 960×540" HiDPI); then the current refresh rate. Note what the Mac picks on a real MacBook (built-in panels may list no 16:9 1x mode; then a smaller-pixel mode or none) and whether the UI size is acceptable.
4. Kept (one switch, no restore) through a retry that succeeds: toggle the TV's Wi-Fi for 10 s while streaming. Restored after: Stop; the TV stopping the stream; TV Home (BYE user); pulling the TV's power (heartbeat → reconnecting keeps the mode for up to 2 min, then the retry gives up and the mode comes back); sleep (`pmset sleepnow`, back on wake while the stream resumes and switches again); Quit; and a crash: `kill -9 $(pgrep TVCastApp)` while streaming — macOS must put the mode back by itself (`.forAppOnly`); after the crash also log out and in to confirm nothing was kept.
5. ru: "Подстраивать разрешение под TV" fits the 300 pt menu.
