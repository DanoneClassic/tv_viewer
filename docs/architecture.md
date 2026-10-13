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
```
- **Auto-start** (driver policy, `StreamAutoStart`): when the session steps from `handshaking` or `pairing` into `ready`, the driver submits `start` with a config negotiated from HELLO_ACK and the main display. Any other entry into `ready` (the TV's `STREAM_STOP`, a stray HELLO_ACK) starts nothing. If capture or encoding cannot start while `ready`, the session fails with `mirroring` (BYE protocol_error).

### ReceiverSession (TV)
```
advertising ─client→ handshaking ─known token→ connected ─STREAM_START→ streaming
                          └ unknown → showingPin ─proof ok→ connected
                                        └ 3 bad → advertising (BYE pairing_failed)
any ─BYE / timeout→ advertising
```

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
