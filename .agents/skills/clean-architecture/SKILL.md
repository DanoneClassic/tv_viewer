---
name: clean-architecture
display-name: Clean Architecture
description: Layer rules for TV Cast Swift and Kotlin. Use when implementing or reviewing code to ensure dependencies point inward only.
disable-model-invocation: true
user-invocable: true
---

## Layer Rules

Dependencies point **inward only**:
```
App → Presentation → Domain ← Infrastructure → Protocol
```

### macOS (SwiftPM targets)
| Target | May import | Contents |
|---|---|---|
| `CastDomain` | Foundation | Entities, state machines, use cases, ports. Pure. |
| `CastProtocol` | Foundation, CryptoKit | Wire codecs, packetizer, reassembler. Pure. |
| `CastInfrastructure` | CastDomain, CastProtocol, Network, ScreenCaptureKit, VideoToolbox, CoreMedia, AVFoundation, Security | Thin adapters: BonjourDeviceBrowser, NWControlChannel, SCKScreenSource, VTH264Encoder, UDPMediaSender, KeychainTrustStore, SystemClock. |
| `CastPresentation` | CastDomain, SwiftUI, Observation | ViewModels + views. ViewModels unit-tested. |
| `TVCastApp` | all | `@main`, wiring only. |
| `TestSupport` | CastDomain, CastProtocol | Fakes, ExamplesTable, GoldenVectors loader. |

### TV (Gradle modules)
| Module | Type | May depend on | Contents |
|---|---|---|---|
| `:domain` | Kotlin/JVM | stdlib, coroutines-core | ReceiverSession, PinGenerator, PairingVerifier, HeartbeatMonitor, ports. |
| `:protocol` | Kotlin/JVM | stdlib | Wire codecs, FrameReassembler, LossTracker, DecodabilityGate, KeyframeRequestLimiter, AudioJitterBuffer. |
| `:transport` | Kotlin/JVM | :domain, :protocol, coroutines, java.net | TcpControlServer, UdpMediaReceiver, ControlConnection. |
| `:platform` | Android lib | :domain, :protocol, :transport | MediaCodecVideoSink, AudioTrackSink, NsdAdvertiser, PrefsTrustStore. |
| `:presentation` | Android lib | :domain, Compose for TV | ViewModels + screens. |
| `:app` | Android app | all | MainActivity, wiring. |
| `:receiver-cli` | Kotlin/JVM app | :domain, :protocol, :transport | Headless fake TV for Mac interop tests. |

## Enforcement
- SwiftPM targets and Gradle modules enforce boundaries at compile time.
- `tools/archlint/layers.toml` defines the rules and is checked by `make arch`.
- Domain and Protocol are **pure**: no I/O, no clocks, no randomness. Inject `Clock`, `RandomSource`, etc.
- Infrastructure adapters are **thin**: all decisions live in Domain or Protocol.
