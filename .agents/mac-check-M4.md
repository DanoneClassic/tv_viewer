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
