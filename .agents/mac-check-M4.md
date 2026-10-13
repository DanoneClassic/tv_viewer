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
