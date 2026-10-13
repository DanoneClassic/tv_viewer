import CastDomain
import Foundation
import Testing
import TestSupport

/// A paired session that was streaming and lost its connection at 0 ms: the first retry is due at 500 ms.
func lostHarness(from stateName: String = "streaming") throws -> SessionHarness {
    var harness = pairedHarness()
    try harness.drive(to: stateName)
    harness.send(.disconnected)
    return harness
}

extension SessionHarness {
    /// Moves the clock to `ms` and lets the timer fire.
    @discardableResult
    mutating func tick(at ms: Int64) -> [SenderEffect] {
        clock.set(ms: ms)
        return send(.tick)
    }

    var retryPhase: ReconnectPhase? { reconnection(session.state)?.phase }
}

private var helloWithToken: HelloRequest {
    HelloRequest(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook", pairingToken: Fixture.token)
}

/// docs/architecture.md "Resilience (T7.3)": each attempt reconnects to the same TV with the
/// trusted token; a successful handshake leaves the session connected again.
@Suite struct SenderSessionRetryAttemptTests {
    @Test func theAttemptWaitsForItsDueTime() throws {
        var harness = try lostHarness()

        #expect(harness.tick(at: 499) == [])
        #expect(harness.retryPhase == .waiting(untilMs: 500))
    }

    @Test func aDueAttemptOpensAConnectionToTheSameTv() throws {
        var harness = try lostHarness()

        #expect(harness.tick(at: 500) == [.openConnection(Fixture.tv.endpoint)])
        #expect(harness.retryPhase == .connecting)
    }

    @Test func theAttemptSaysHelloWithTheTrustedToken() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.clock.set(ms: 620)

        #expect(harness.send(.connectionEstablished) == [.sendHello(helloWithToken)])
        #expect(harness.retryPhase == .handshaking(helloSentAt: 620))
    }

    @Test func anAcceptedAttemptIsConnectedAgain() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.send(.connectionEstablished)

        #expect(harness.send(.helloAckReceived(Fixture.ack(.ok))) == [])
        #expect(harness.label == "ready")
    }

    /// A discovered TV is retried by its Bonjour service name, which resolves again on every
    /// attempt, so a TV that got a new address is still found.
    @Test func aDiscoveredTvIsRetriedByItsServiceName() {
        let discovered = TVDevice(
            id: "tv-9", name: "Bedroom", model: nil, endpoint: .service(name: "Bedroom"),
            maxResolution: nil, videoCodecs: ["h264"], source: .discovered)
        var harness = SessionHarness(trustStore: InMemoryTrustStore(tokens: [discovered.id: Fixture.token]))
        harness.send(.connectRequested(discovered))
        harness.send(.connectionEstablished)
        harness.send(.helloAckReceived(Fixture.ack(.ok)))
        harness.send(.disconnected)

        #expect(harness.tick(at: 500) == [.openConnection(.service(name: "Bedroom"))])
    }
}
