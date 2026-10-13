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

/// Every attempt that does not get through waits for the next one, until the 2 minutes are up.
@Suite struct SenderSessionRetryFailureTests {
    @Test(arguments: [SenderEvent.connectionFailed, .disconnected])
    func anAttemptThatCannotConnectWaitsForTheNext(event: SenderEvent) throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.clock.set(ms: 700)

        #expect(harness.send(event) == [])
        #expect(harness.retryPhase == .waiting(untilMs: 1_700))
    }

    @Test func anAttemptDroppedDuringTheHandshakeWaitsForTheNext() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.send(.connectionEstablished)
        harness.clock.set(ms: 900)

        #expect(harness.send(.disconnected) == [])
        #expect(harness.retryPhase == .waiting(untilMs: 1_900))
    }

    /// docs/protocol.md §2.3: at most 5 s for HELLO_ACK; exactly 5 s is still in time.
    @Test func anUnansweredHelloIsGivenUpAfterFiveSeconds() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.clock.set(ms: 620)
        harness.send(.connectionEstablished)

        #expect(harness.tick(at: 5_620) == [])
        #expect(harness.tick(at: 5_621) == [.closeConnection])
        #expect(harness.retryPhase == .waiting(untilMs: 6_621))
    }

    /// The loss stood for a failure (the connection dropped): after the last attempt it is shown.
    @Test func afterTwoMinutesOfFailedAttemptsTheLossIsShown() throws {
        var harness = try lostHarness()
        var opened = 0
        var last: [SenderEffect] = []
        while case .waiting(let due)? = harness.retryPhase {
            if harness.tick(at: due) == [.openConnection(Fixture.tv.endpoint)] { opened += 1 }
            last = harness.send(.connectionFailed)
        }

        #expect(opened == 16)
        #expect(harness.label == "failed(connection)")
        #expect(last == [.reportFailure(.connection)])
    }

    /// The TV said BYE user (its app went to the background): no failure to show, the menu is idle.
    @Test func aTvThatLeftOnPurposeEndsIdleAfterTheLastAttempt() throws {
        var harness = pairedHarness()
        try harness.drive(to: "ready")
        harness.send(.byeReceived(.user))
        var last: [SenderEffect] = []
        while case .waiting(let due)? = harness.retryPhase {
            harness.tick(at: due)
            last = harness.send(.connectionFailed)
        }

        #expect(harness.label == "idle")
        #expect(last == [])
    }
}
