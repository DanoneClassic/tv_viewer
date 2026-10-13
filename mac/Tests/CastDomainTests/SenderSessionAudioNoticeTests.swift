import CastDomain
import Foundation
import Testing
import TestSupport

/// The sound capture died while the picture goes on: the session passes this on to the UI as an
/// effect, and changes nothing else (no sound is better than no picture).
@Suite struct SenderSessionAudioNoticeTests {
    @Test func aLostAudioPathWhileStreamingIsReportedAndTheStreamGoesOn() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        let effects = harness.send(.audioFailed)

        #expect(effects == [.reportAudioFailure])
        #expect(harness.label == "streaming")
    }

    @Test(arguments: ["idle", "connecting", "handshaking", "awaitingPin", "ready"])
    func aLateAudioFailureOutsideAStreamIsIgnored(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)
        let before = harness.label

        let effects = harness.send(.audioFailed)

        #expect(effects.isEmpty)
        #expect(harness.label == before)
    }
}
