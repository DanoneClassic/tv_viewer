# Architecture

## Data path

```
Mac (sender)                                                    Android TV (receiver)
─────────────                                                   ─────────────────────
ScreenCaptureKit ─ CVPixelBuffer ─▶ VideoToolbox H.264 ─┐       UDP socket ─▶ Depacketizer ─▶ FrameReassembler
   (display + system audio)        (realtime, no B,    │                         │                │
                                    low-latency RC)    ▼                         │         DecodabilityGate ─▶ MediaCodec ─▶ SurfaceView
                                            AVCC→AnnexB + Packetizer ─ UDP ──▶   │
ScreenCaptureKit audio ─▶ Float32→S16 PCM ─▶ Packetizer (5 ms) ─ UDP ────────▶   └─▶ AudioJitterBuffer ─▶ AudioTrack (low latency)

Control (TCP, JSON frames): HELLO / pairing / STREAM_START / RECEIVER_REPORT / KEYFRAME_REQUEST / PING
BitrateController (sender) ◀── RECEIVER_REPORT ◀── LossTracker (receiver)
```

Latency budget (1080p60 on 5 GHz Wi-Fi), with a glass-to-glass target of **≤ 100 ms**:
capture ≈ 16 ms · encode ≈ 5–8 ms · network ≈ 2–10 ms · reassembly 0–16 ms · decode ≈ 8–16 ms · display ≈ 16 ms.

## Layers and modules

```
            ┌──────────────┐
            │     App      │  composition root (TVCastApp / :app)
            └──────┬───────┘
         ┌─────────┴──────────┐
         ▼                    ▼
 ┌──────────────┐    ┌─────────────────┐
 │ Presentation │    │ Infrastructure  │──────────┐
 └──────┬───────┘    └───────┬─────────┘          ▼
        │                    │ implements   ┌───────────┐
        ▼                    ▼ ports        │ Protocol  │ (pure wire logic)
      ┌──────────────────────────┐          └───────────┘
      │          Domain          │ (pure: entities, state machines, use cases, ports)
      └──────────────────────────┘
```

### Mac — SwiftPM package `mac/`

| Target | May import | Contents |
|---|---|---|
| `CastDomain` | Foundation | `TVDevice`, `DeviceDirectory`, `SenderSession` (state machine), `PairingFlow`, `StreamConfigNegotiator`, `BitrateController`, ports: `DeviceBrowser`, `ControlChannel`, `MirroringPipeline`, `TrustStore`, `Clock` |
| `CastProtocol` | Foundation, CryptoKit | `ControlFrameCodec`, `ControlMessage`, `MediaPacketHeader`, `Packetizer`, `AnnexB`, `PairingProof`, `PCMConverter` |
| `CastInfrastructure` | CastDomain, CastProtocol, Network, ScreenCaptureKit, VideoToolbox, CoreMedia, AVFoundation, Security | `BonjourDeviceBrowser`, `NWControlChannel`, `SCKScreenSource`, `VTH264Encoder`, `UDPMediaSender`, `KeychainTrustStore`, `SystemClock` |
| `CastPresentation` | CastDomain, SwiftUI, Observation | `MenuBarViewModel`, `PairingViewModel`, views (`MenuContentView`, `DeviceRow`, `PinEntryView`, `SettingsView`) |
| `TVCastApp` (executable) | all | `@main` `MenuBarExtra`, wiring |
| `TestSupport` | CastDomain, CastProtocol | fakes (`FakeClock`, `FakeControlChannel`…), `ExamplesTable` (Gherkin examples loader), `GoldenVectors` |

### TV — Gradle `tv/`

| Module | Type | May depend on | Contents |
|---|---|---|---|
| `:domain` | Kotlin/JVM | stdlib, coroutines-core | `ReceiverSession` (state machine), `PinGenerator`, `PairingVerifier`, `TrustStore` port, `HeartbeatMonitor`, `ReceiverIdentity` |
| `:protocol` | Kotlin/JVM | stdlib | `ControlFrameCodec`, `ControlMessage`, `MediaPacketHeader`, `FrameReassembler`, `LossTracker`, `DecodabilityGate`, `KeyframeRequestLimiter`, `VideoReceivePath` (datagram to decoder), `H264CodecConfig`, `VideoDecoderPolicy`, `AudioJitterBuffer`, `AudioReceivePath` (datagram to jitter buffer) |
| `:transport` | Kotlin/JVM | :domain, :protocol, coroutines, java.net | `TcpControlServer`, `UdpMediaReceiver`, `ControlConnection`, `AudioPlayoutBuffer`, `AudioPlayback` |
| `:platform` | Android lib | :domain, :protocol, :transport | `NsdAdvertiser`, `MediaCodecVideoSink`, `AudioTrackSink`, `PrefsTrustStore` |
| `:presentation` | Android lib | :domain, Compose for TV | `ReceiverViewModel`, screens `IdleScreen`, `PairingScreen`, `StreamingScreen` |
| `:app` | Android app | all | `MainActivity`, wiring, manifest (leanback launcher) |
| `:receiver-cli` | Kotlin/JVM app | :domain, :protocol, :transport | a headless fake TV for Mac interop tests (`make interop`) |

Only `:platform`, `:presentation` and `:app` touch Android. Everything else runs on the plain JVM, which makes it fast to test and lets PIT mutate it.

### Threads (TV media)

| Thread | Owner | Does | Must never |
|---|---|---|---|
| `tvcast-media-receive` | `UdpMediaReceiver` | `receive()`, routes each datagram by its stream nibble (`MediaPacket.streamOf`): video runs through `VideoReceivePath` to `MediaCodecVideoSink.offer`; audio goes into the stream's `AudioPlayoutBuffer.offer` | block (no waiting on a codec buffer, no blocking audio write) |
| `tvcast-audio-playback` | `AudioPlayback` (inside `AudioTrackSink`), one per stream | `AudioPlayoutBuffer.nextChunk()` every 5 ms, then a blocking `AudioTrack.write`, which paces it; runs at `THREAD_PRIORITY_URGENT_AUDIO` | hold the playout lock across the write |
| `tvcast-video-decoder` | `MediaCodecVideoSink` | MediaCodec callbacks | take the sink's lock |
| control input loop | `TcpControlServer` | `UdpMediaReceiver.start/stop` (STREAM_START, STREAM_STOP, teardown), which start and stop both sinks | — |

**Audio jitter buffer ownership.** `AudioJitterBuffer` and the `AudioReceivePath` that owns it are not thread-safe. Each stream's `AudioReceivePath` is created inside its `AudioPlayoutBuffer` and never handed out; every access (the receive thread's `offer`, the playback thread's `nextChunk`) goes through that buffer's single lock, held only for the in-memory queue operation. `AudioPlayoutBufferTest` races a real receive thread against a real playback thread to check it.

All audio decisions are pure (`:protocol`): start at 40 ms, catch-up above 120 ms, silence while buffering or after an underrun (`AudioJitterBuffer`); only single-fragment 960-byte audio packets are queued; by sample index, a duplicate or a packet up to 40 ms late is dropped, a gap of up to 40 ms is filled with silence, a larger jump either way is queued as a discontinuity (`AudioReceivePath`, `specs/features/receiver/audio_receive_path.feature`). Audio never reaches the video path, its keyframe gate or RECEIVER_REPORT (§4.8 counts video only). A STREAM_START audio format other than PCM 48 kHz stereo, or a speaker that cannot open, plays video only.

## State machines

### SenderSession (Mac)
```
idle ─connect(tv)→ connecting ─tcp ok→ handshaking ─ack ok→ ready ─start→ streaming
                      │                    │  └ack pairing_required→ awaitingPin ─pin→ pairing ─ok→ ready
                      └ fail → failed(reason)   └ version_mismatch → failed          └ wrong → awaitingPin (attemptsLeft) / failed
streaming ─stop / BYE / heartbeat timeout→ idle | failed(reason)
ready | streaming ─lost, trusted TV (Resilience)→ reconnecting{waiting → connecting → handshaking} ─ack ok→ ready
reconnecting ─window over / pairing_required / verdict→ idle | failed(reason)   ─stop / pick a TV→ idle | connecting
streaming ─sleep→ reconnecting{asleep} ─wake→ reconnecting{waiting}
```
- **Auto-start** (driver policy, `StreamAutoStart`): when the session steps from `handshaking` or `pairing` into `ready`, the driver submits `start` with a config negotiated from HELLO_ACK and the main display. A retry that reaches `ready` starts a stream only if the lost session was streaming. Any other entry into `ready` (the TV's `STREAM_STOP`, a stray HELLO_ACK) starts nothing. If capture or encoding cannot start while `ready`, the session fails with `mirroring` (BYE protocol_error).

### ReceiverSession (TV)
```
advertising ─client→ handshaking ─known token→ connected ─STREAM_START→ streaming
                          └ unknown → showingPin ─proof ok→ connected
                                        └ 3 bad → advertising (BYE pairing_failed)
any ─BYE / timeout→ advertising
```

## Resilience (T7.3)

No wire change; these are policies on top of `BYE` and the heartbeat.

**Mac (sender)**
- **Auto-reconnect.** When a live session (`ready` or `streaming`) ends for a reason the user did not cause — heartbeat timeout, connection dropped, network path change, a `BYE{timeout}` or `BYE{protocol_error}` from the TV — the sender retries the same TV with a trusted token only (never shows a PIN prompt on its own): after 0.5 s, then 1, 2, 4, 8 s, then every 10 s, for at most **2 minutes** in total. An attempt whose connection has not opened after **5 s** (for example a Bonjour name that does not resolve while the TV is off the network) is closed and counts as a failed attempt. A `BYE{user}` from the TV ends a live session idle with no retry (ADR-007); a retry *attempt* answered `BYE{user}` is a failed attempt and the loop goes on. A successful handshake auto-starts streaming again if the session was streaming before. A user action (Stop, Disconnect, picking another TV, Quit) cancels the retry at once. A live session that ends with `BYE{busy}`, `BYE{version_mismatch}` or `BYE{pairing_failed}`, or a TV with no stored token, never retries. A retry *attempt* answered `BYE{busy}` is only a failed attempt and the loop goes on: after a network change the TV still holds the dead session until its 3 s heartbeat ends, so the first attempts are parked and told busy (§2.3). Losses the Mac causes itself (a mirroring failure, a malformed frame) never retry, and a connect the user just asked for that fails is shown, not retried.
- **Sleep / wake.** On system sleep the sender sends `BYE{user}` and stops capture (the TV returns to idle at once instead of waiting 3 s). On wake it reconnects as above if it was streaming before sleep.
- **Network change.** When the active network path changes (e.g. Wi-Fi to Ethernet, another SSID), the sender drops the session without waiting for the heartbeat and enters the retry loop; discovery restarts so a TV with a new address is found by name.
- All timing is driven by the injected clock; the retry policy is a pure domain type.

**TV (receiver)**
- **Backgrounded (changed by ADR-007).** When the app leaves the foreground (`onStop`), the receiver sends `BYE{user}` to an active sender, releases the decoder and audio and closes the media port, but keeps serving and advertising from its foreground service. A retry (`intent:"reconnect"`) while the app is not shown hears `BYE{user}`; a connect the user chose (`intent:"user"`) brings the app forward (ADR-007, below).
- **Network change.** On a connectivity change the receiver re-registers its NSD service (and its `res`/addresses) so the new address is advertised; an active session that lost its path ends through the heartbeat (3 s).
- The pairing back-off (ADR-006) is in memory and survives backgrounding but not process death.
- How (TV implementation): the decisions are a pure `ReceiverLifecycle` in `:domain` (the service started/stopped, the app shown/hidden × the network the service was published on → start serving, stop serving, tell the receiver shown/hidden, advertise again; `specs/features/session/receiver_lifecycle.feature`). `ReceiverLifecycleDriver` (`:transport`) runs them one at a time on its own thread, so `onStart`/`onStop` and the network callback never block. Stopping is `ReceiverSession`'s `ReceiverStopped`, which now says `BYE{user}` to the active sender after undoing what the state started; a **parked** sender (reconnect grace) was never served, so it is only hung up on. The `TcpControlServer` object lives for the whole process (held by the `Application`) and can be started again after `close()`, so the back-off and the state flows the screen observes stay with it; each start gets fresh sockets, threads and queues.
- **Wake to mirror (ADR-007, T8.4).** `ReceiverService`, a foreground service of type `connectedDevice` (low-priority notification), is started after boot and after an app update (`BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`; Android 15 does not restrict `connectedDevice` after boot) and whenever the activity starts; its start and end are the lifecycle's `ServiceStarted`/`ServiceStopped`, which start and stop serving. The activity's `onStart`/`onStop` are reported as shown/hidden and reach the session as `ReceiverShown`/`ReceiverHidden`; the session keeps a receiver-wide `ReceiverPresence` beside the back-off. While not shown, a HELLO with `intent:"user"` (or none) moves the session to `awaitingForeground` with the effect `BringToForeground`; once the activity reports itself shown (within 3 s) the HELLO is answered as usual, otherwise, or when the app may not start itself (no "Display over other apps", `Settings.canDrawOverlays`), the sender hears `BYE{user}`. A HELLO with `intent:"reconnect"` while not shown hears `BYE{user}`. Hiding ends a live session with `BYE{user}` (the media released) and lets a waiting sender in; no decoder, audio track or media port is opened while the app is not shown (`specs/features/session/receiver_presence.feature`). The idle screen asks once for the permission, with a button to `ACTION_MANAGE_OVERLAY_PERMISSION` (app details as the fallback).
- A network is named by the default network's routable IPv4 addresses (IPv6 privacy addresses rotate on their own). The first report after a start is the network the service was just published on; losing the network forgets it, so Wi-Fi off and on again re-advertises even on the same address. The NSD advertiser keeps what was asked last apart from what NSD is still doing, so a quick stop/start or a refresh during a pending (un)registration is never lost.

## Match TV display mode (T8.7)

Like AirPlay's "Optimise for: AirPlay display". When the setting "Match TV" is on (the default) and a stream starts, the sender switches the captured Mac display to a display mode whose aspect ratio equals the TV's (from `HELLO_ACK.display`), then negotiates the stream from the new size, so the picture fills the TV with no bars. It is a public display-mode switch, not a virtual display (ADR-001).
- **Choice** (pure, `DisplayModeChooser`): among the display's modes with the TV aspect ratio (exact integer cross-multiplication, ±0.5 % tolerance) prefer the mode whose **pixel** size is closest to (and not above) min(TV display, profile limit) — so a 1080p TV gets a mode of 1920×1080 pixels, not a HiDPI "looks like 960×540" one with a huge UI — then, on a tie, the larger desktop (the non-HiDPI mode, more points), then the same refresh rate as now; no such mode → keep the current mode (the TV letterboxes, §4.7).
- **Switch and restore:** the switch is made with `CGBeginDisplayConfiguration` / `CGConfigureDisplayWithDisplayMode` / `CGCompleteDisplayConfiguration(.forAppOnly)`, so macOS itself restores the mode when the app quits or crashes (`.forSession` would keep it until logout). The sender restores the original mode when the stream ends for any reason (Stop, BYE, failure, retry giving up), before sleep, and on quit. A T7.3 retry keeps the switched mode during its window and restores it if the retry gives up.
- If the switch fails, the stream starts in the current mode (letterbox) and nothing is shown to the user.
- **Settle:** there is no explicit wait. The switch is made while the stream is planned (`StreamAutoStart`, before `STREAM_START`), `CGCompleteDisplayConfiguration` returns once the mode is set, and the capture starts only after `STREAM_STARTED`, when ScreenCaptureKit reads the display again with its new size. Frames captured while the panel still re-syncs are scaled into the negotiated size (`preservesAspectRatio`), so at worst the first second is black or scaled.
- **Where (Mac):** `DisplayModeChooser` and `DisplayModeMatcher` (CastDomain) decide; `CGDisplayModes` (CastInfrastructure) only lists, switches and restores. `SessionDriver` restores whenever the session is neither streaming nor retrying, unless that same update starts a stream again (a successful retry keeps its mode); the Quit row restores before the app terminates.

## Emulator topology (checkpoints)

The Android emulator sits behind NAT (10.0.2.15), so mDNS does not cross over to the host. The checkpoint path works like this:
- `adb forward tcp:47800 tcp:47800`: the Mac app connects to `127.0.0.1:47800` using manual entry.
- `adb emu redir add udp:47801:47801`: UDP media from the Mac to `127.0.0.1:47801` reaches the TV app. The TV app's media port is fixed with the debug setting `mediaPort=47801`.
- Discovery is verified separately, with unit tests, NSD registration logs and a real TV at the final checkpoint.

## Decisions (see `adr/`)
- ADR-001 Mirroring-only via ScreenCaptureKit (no private virtual display API).
- ADR-002 UDP media + TCP control; freshness over completeness; no retransmission.
- ADR-003 PCM audio in v1 (1.5 Mbps is negligible on a LAN and adds zero codec delay). Opus is a later option.
- ADR-004 Android TV as the only receiver platform.
