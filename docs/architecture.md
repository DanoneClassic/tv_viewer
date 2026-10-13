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
| `:protocol` | Kotlin/JVM | stdlib | `ControlFrameCodec`, `ControlMessage`, `MediaPacketHeader`, `FrameReassembler`, `LossTracker`, `DecodabilityGate`, `KeyframeRequestLimiter`, `VideoReceivePath` (datagram to decoder), `H264CodecConfig`, `VideoDecoderPolicy`, `AudioJitterBuffer` |
| `:transport` | Kotlin/JVM | :domain, :protocol, coroutines, java.net | `TcpControlServer`, `UdpMediaReceiver`, `ControlConnection` |
| `:platform` | Android lib | :domain, :protocol, :transport | `NsdAdvertiser`, `MediaCodecVideoSink`, `AudioTrackSink`, `PrefsTrustStore` |
| `:presentation` | Android lib | :domain, Compose for TV | `ReceiverViewModel`, screens `IdleScreen`, `PairingScreen`, `StreamingScreen` |
| `:app` | Android app | all | `MainActivity`, wiring, manifest (leanback launcher) |
| `:receiver-cli` | Kotlin/JVM app | :domain, :protocol, :transport | a headless fake TV for Mac interop tests (`make interop`) |

Only `:platform`, `:presentation` and `:app` touch Android. Everything else runs on the plain JVM, which makes it fast to test and lets PIT mutate it.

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
