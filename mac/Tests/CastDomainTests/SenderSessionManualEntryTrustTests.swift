import CastDomain
import Foundation
import Testing
import TestSupport

/// A TV entered by hand has a local id (`manual:host:port`) that differs from the receiver's own
/// deviceId, so the pairing token must also be findable under the id the next connect uses.
@Suite struct SenderSessionManualEntryTrustTests {
    private let manualTV = TVDevice(
        id: "manual:192.168.1.20:47800",
        name: "192.168.1.20",
        model: nil,
        endpoint: .hostPort(host: "192.168.1.20", port: 47800),
        maxResolution: nil,
        videoCodecs: [],
        source: .manual
    )

    /// Runs the pairing and saves every `storeTrust` effect, as the trust store adapter would.
    private func pair(_ harness: inout SessionHarness) -> [SenderEffect] {
        harness.send(.connectRequested(manualTV))
        harness.send(.connectionEstablished)
        harness.send(.helloAckReceived(Fixture.ack(.pairingRequired, nonce: Fixture.nonce)))
        harness.send(.pinSubmitted(Fixture.pin))
        let effects = harness.send(.pairResultReceived(PairResult(ok: true, pairingToken: Fixture.token, attemptsLeft: 3)))
        for case let .storeTrust(receiverId, token) in effects {
            harness.trustStore.save(token: token, forReceiver: receiverId)
        }
        return effects
    }

    @Test func pairingAManualTvStoresTheTokenUnderBothIds() {
        var harness = SessionHarness()

        let effects = pair(&harness)

        #expect(effects == [
            .hidePinPrompt,
            .storeTrust(receiverId: Fixture.receiver.deviceId, pairingToken: Fixture.token),
            .storeTrust(receiverId: manualTV.id, pairingToken: Fixture.token),
        ])
    }

    @Test func reconnectingToAPairedManualTvPresentsTheTokenAndSkipsThePin() {
        var harness = SessionHarness()
        _ = pair(&harness)
        harness.send(.stopRequested)

        harness.send(.connectRequested(manualTV))
        let hello = harness.send(.connectionEstablished)
        let ack = harness.send(.helloAckReceived(Fixture.ack(.ok)))

        let expected = HelloRequest(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook", pairingToken: Fixture.token)
        #expect(hello == [.sendHello(expected)])
        #expect(ack == [])
        #expect(harness.label == "ready")
    }
}
