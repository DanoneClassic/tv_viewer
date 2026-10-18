import CastDomain
import Foundation
import Testing
import TestSupport

/// docs/protocol.md §5.1 "Pixel-rate adaptation": a lower rung is a new stream on the same link,
/// stopped the way a settings change stops it.
@Suite struct SenderSessionPixelRateTests {
    @Test func aPixelRateStepStopsTheStreamAndKeepsTheSession() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        let effects = harness.send(.pixelRateStepRequested)

        #expect(effects == [.stopMirroring, .sendStreamStop])
        #expect(harness.label == "ready")
    }

    @Test func aPixelRateStepWithoutAStreamDoesNothing() throws {
        var harness = SessionHarness()
        try harness.drive(to: "ready")

        #expect(harness.send(.pixelRateStepRequested) == [])
        #expect(harness.label == "ready")
    }
}
