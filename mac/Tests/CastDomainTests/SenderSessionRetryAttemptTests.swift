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

        #expect(opened == 15)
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

/// What the TV answers a retry decides whether it goes on: a retry never asks for a PIN.
@Suite struct SenderSessionRetryAnswerTests {
    /// A retry that reached the TV and said HELLO at 500 ms.
    private func handshakingRetry() throws -> SessionHarness {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.send(.connectionEstablished)
        return harness
    }

    /// The TV forgot this Mac: the retry ends quietly and the TV leaves its PIN screen.
    @Test func aTvThatWantsAPinStopsTheRetryWithoutAPrompt() throws {
        var harness = try handshakingRetry()

        let effects = harness.send(.helloAckReceived(Fixture.ack(.pairingRequired, nonce: Fixture.nonce)))

        #expect(harness.label == "idle")
        #expect(effects == [.sendBye(.user), .closeConnection])
    }

    @Test func aVersionMismatchStopsTheRetryAndIsShown() throws {
        var harness = try handshakingRetry()

        let effects = harness.send(.helloAckReceived(Fixture.ack(.versionMismatch)))

        #expect(harness.label == "failed(version_mismatch)")
        #expect(effects == [.sendBye(.versionMismatch), .closeConnection, .reportFailure(.versionMismatch)])
    }

    @Test(arguments: [ByeReason.busy, .user, .timeout, .protocolError])
    func aByeThatIsNoVerdictWaitsForTheNextAttempt(reason: ByeReason) throws {
        var harness = try handshakingRetry()
        harness.clock.set(ms: 1_000)

        #expect(harness.send(.byeReceived(reason)) == [.closeConnection])
        #expect(harness.retryPhase == .waiting(untilMs: 2_000))
    }

    @Test(arguments: [(ByeReason.versionMismatch, SessionFailure.versionMismatch), (.pairingFailed, .pairingFailed)])
    func aVerdictByeStopsTheRetryAndIsShown(reason: ByeReason, failure: SessionFailure) throws {
        var harness = try handshakingRetry()

        let effects = harness.send(.byeReceived(reason))

        #expect(harness.session.state == .failed(failure))
        #expect(effects == [.closeConnection, .reportFailure(failure)])
    }

    @Test(arguments: [SenderEvent.protocolErrorReceived, .unknownMessageReceived])
    func aMalformedHandshakeStopsTheRetry(event: SenderEvent) throws {
        var harness = try handshakingRetry()

        let effects = harness.send(event)

        #expect(harness.label == "failed(protocol_error)")
        #expect(effects == [.sendBye(.protocolError), .closeConnection, .reportFailure(.protocolError)])
    }

    /// The pairing was removed while waiting: no attempt without a token, the loss is shown.
    @Test func aRemovedTokenEndsTheRetryAtItsNextAttempt() throws {
        var harness = try lostHarness()
        harness.trustStore.remove(forReceiver: Fixture.tv.id)

        let effects = harness.tick(at: 500)

        #expect(harness.label == "failed(connection)")
        #expect(effects == [.reportFailure(.connection)])
    }
}

/// Stop, Disconnect or picking a TV cancels a retry at once, whatever it is doing.
@Suite struct SenderSessionRetryCancelTests {
    private static let otherTv = TVDevice(
        id: "tv-2", name: "Kitchen", model: nil, endpoint: .hostPort(host: "192.168.1.30", port: 47800),
        maxResolution: nil, videoCodecs: ["h264"], source: .manual)

    /// A retry in the given phase, and what closes its attempt.
    private static let phases: [(String, [SenderEvent], [SenderEffect])] = [
        ("waiting", [], []),
        ("connecting", [.tick], [.closeConnection]),
        ("handshaking", [.tick, .connectionEstablished], [.sendBye(.user), .closeConnection]),
    ]

    private func retry(through events: [SenderEvent]) throws -> SessionHarness {
        var harness = try lostHarness()
        harness.clock.set(ms: 500)
        events.forEach { harness.send($0) }
        return harness
    }

    @Test(arguments: phases)
    func stopEndsTheRetry(phase: String, events: [SenderEvent], closing: [SenderEffect]) throws {
        var harness = try retry(through: events)

        #expect(harness.send(.stopRequested) == closing, "\(phase)")
        #expect(harness.label == "idle")
    }

    @Test(arguments: phases)
    func pickingATvEndsTheRetryAndConnectsToIt(phase: String, events: [SenderEvent], closing: [SenderEffect]) throws {
        var harness = try retry(through: events)

        #expect(harness.send(.connectRequested(Self.otherTv)) == closing + [.openConnection(Self.otherTv.endpoint)], "\(phase)")
        #expect(harness.session.state == .connecting(Self.otherTv))
    }
}

/// Edges of the schedule: the connect phase has no timer of its own, and a policy can leave no room.
@Suite struct SenderSessionRetryEdgeTests {
    /// TCP gives up on a silent host by itself (ControlConnectionSetup, 5 s), so the timer waits.
    @Test func anAttemptStillConnectingIsLeftToTcp() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)

        #expect(harness.tick(at: 60_000) == [])
        #expect(harness.retryPhase == .connecting)
    }

    private func session(windowMs: Int64) -> SenderSession {
        SenderSession(
            identity: Fixture.identity,
            trustStore: InMemoryTrustStore(tokens: [Fixture.tv.id: Fixture.token]),
            proofSigner: FakePairingProofSigner(),
            clock: FakeClock(),
            reconnectPolicy: ReconnectPolicy(delaysMs: [500], steadyDelayMs: 500, windowMs: windowMs))
    }

    private func streaming(_ session: inout SenderSession) {
        for event in [SenderEvent.connectRequested(Fixture.tv), .connectionEstablished, .helloAckReceived(Fixture.ack(.ok)),
                      .startRequested(Fixture.config)] {
            _ = session.handle(event)
        }
    }

    @Test func aWindowTooShortForAnyAttemptEndsTheSessionAsBefore() {
        var sut = session(windowMs: 499)
        streaming(&sut)

        #expect(sut.handle(.disconnected) == [.stopMirroring, .reportFailure(.connection)])
        #expect(sut.state == .failed(.connection))
    }

    @Test func aWakeWithNoRoomForAnAttemptIsIdle() {
        var sut = session(windowMs: 499)
        streaming(&sut)
        _ = sut.handle(.systemWillSleep)

        #expect(sut.handle(.systemDidWake) == [])
        #expect(sut.state == .idle)
    }
}

/// The state name the feature uses, with the retry phase spelled out.
func retryLabel(_ state: SenderState) -> String {
    guard let phase = reconnection(state)?.phase else { return stateLabel(state) }
    switch phase {
    case .waiting: return "reconnecting(waiting)"
    case .connecting: return "reconnecting(connecting)"
    case .handshaking: return "reconnecting(handshaking)"
    case .asleep: return "reconnecting(asleep)"
    }
}

/// specs/features/session/sender_reconnect.feature "the answer to an attempt's HELLO".
@Suite struct SenderSessionRetryAnswerFeatureTests {
    private static let answers: [String: SenderEvent] = [
        "HELLO_ACK with status ok": .helloAckReceived(Fixture.ack(.ok)),
        "HELLO_ACK with status pairing_required": .helloAckReceived(Fixture.ack(.pairingRequired, nonce: Fixture.nonce)),
        "HELLO_ACK with status version_mismatch": .helloAckReceived(Fixture.ack(.versionMismatch)),
        "BYE with reason busy": .byeReceived(.busy),
        "BYE with reason user": .byeReceived(.user),
        "BYE with reason timeout": .byeReceived(.timeout),
        "BYE with reason protocol_error": .byeReceived(.protocolError),
        "BYE with reason version_mismatch": .byeReceived(.versionMismatch),
        "BYE with reason pairing_failed": .byeReceived(.pairingFailed),
        "the connection drops": .disconnected,
    ]

    private static let effects: [String: [SenderEffect]] = [
        "none": [],
        "the connection is closed": [.closeConnection],
        "BYE user is sent, the connection is closed": [.sendBye(.user), .closeConnection],
        "BYE version_mismatch is sent, the connection is closed, an error is shown":
            [.sendBye(.versionMismatch), .closeConnection, .reportFailure(.versionMismatch)],
    ]

    @Test(arguments: try ExamplesTable.load(feature: "session/sender_reconnect", outline: "the answer to an attempt's HELLO"))
    func anAttemptAnswerEndsAsTheFeatureSays(row: ExampleRow) throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.send(.connectionEstablished)
        harness.clock.set(ms: 1_000)
        let answer = try #require(Self.answers[try row.string("answer")], "unknown answer in the feature")

        let effects = harness.send(answer)

        let nextState = try row.string("nextState")
        #expect(retryLabel(harness.session.state) == nextState)
        #expect(effects == (try expectedEffects(try row.string("effects"), endingIn: nextState)))
    }

    private static let failures: [String: SessionFailure] = [
        "failed(version_mismatch)": .versionMismatch, "failed(pairing_failed)": .pairingFailed,
    ]

    /// The effects the feature names; "an error is shown" reports the failure of the next state.
    private func expectedEffects(_ named: String, endingIn nextState: String) throws -> [SenderEffect] {
        if let effects = Self.effects[named] { return effects }
        #expect(named == "the connection is closed, an error is shown", "unknown effects in the feature")
        let failure = try #require(Self.failures[nextState], "\(nextState) is not a failure")
        return [.closeConnection, .reportFailure(failure)]
    }
}
