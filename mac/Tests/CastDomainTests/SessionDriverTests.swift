import CastDomain
import Foundation
import Testing
import TestSupport

/// A driver wired to fakes, with a helper that waits for the update a condition describes.
private struct Rig {
    let connector = FakeControlConnector()
    let driver: SessionDriver
    var updates: AsyncStream<SessionUpdate>.AsyncIterator

    init(trustSaver: FakeTrustSaver = FakeTrustSaver()) {
        let session = SenderSession(
            identity: Fixture.identity,
            trustStore: InMemoryTrustStore(),
            proofSigner: FakePairingProofSigner(),
            clock: FakeClock()
        )
        driver = SessionDriver(session: session, connector: connector, trustSaver: trustSaver)
        updates = driver.updates.makeAsyncIterator()
    }

    /// Consumes updates until one satisfies `predicate`.
    @discardableResult
    mutating func next(where predicate: (SessionUpdate) -> Bool = { _ in true }) async -> SessionUpdate? {
        while let update = await updates.next() {
            if predicate(update) { return update }
        }
        return nil
    }

    /// Submits the TV connect request and waits until the connection exists.
    mutating func connect() async -> FakeControlConnection {
        driver.submit(.connectRequested(Fixture.tv))
        await next()
        return connector.connections[0]
    }

    /// Feeds `event` as the receiver's and waits for the session to have handled it.
    @discardableResult
    mutating func receive(_ event: SenderEvent, on connection: FakeControlConnection) async -> SessionUpdate? {
        connection.push(event)
        return await next { $0.event == event }
    }
}

@Suite struct SessionDriverTests {
    @Test func connectRequestOpensAConnectionToTheTvEndpoint() async {
        var rig = Rig()
        rig.driver.submit(.connectRequested(Fixture.tv))
        let update = await rig.next()
        #expect(update?.state == .connecting(Fixture.tv))
        #expect(rig.connector.endpoints == [Fixture.tv.endpoint])
    }

    @Test func connectionEventsReachTheSessionAndItsFramesGoOut() async {
        var rig = Rig()
        let connection = await rig.connect()
        await rig.receive(.connectionEstablished, on: connection)
        #expect(connection.sent == [.sendHello(Fixture.hello)])
    }

    @Test func updatesCarryTheEffectsForThePresentation() async {
        var rig = Rig()
        let connection = await rig.connect()
        await rig.receive(.connectionEstablished, on: connection)
        let update = await rig.receive(.helloAckReceived(Fixture.ack(.pairingRequired, nonce: Fixture.nonce)), on: connection)
        #expect(update?.effects == [.showPinPrompt(attemptsLeft: 3)])
        #expect(connection.sent == [.sendHello(Fixture.hello)], "UI effects never reach the wire")
    }

    @Test func pairedTokenIsSavedUnderEveryIdTheNextHelloMayUse() async {
        let saver = FakeTrustSaver()
        var rig = Rig(trustSaver: saver)
        let connection = await rig.connect()
        await rig.receive(.connectionEstablished, on: connection)
        await rig.receive(.helloAckReceived(Fixture.ack(.pairingRequired, nonce: Fixture.nonce)), on: connection)
        rig.driver.submit(.pinSubmitted(Fixture.pin))
        await rig.next { $0.event == .pinSubmitted(Fixture.pin) }
        let paired = PairResult(ok: true, pairingToken: Fixture.token, attemptsLeft: 3)
        await rig.receive(.pairResultReceived(paired), on: connection)
        #expect(saver.tokens == ["tv-1": Fixture.token])
    }

    @Test func failedTokenSaveIsReportedBackToTheSession() async {
        var rig = Rig(trustSaver: FakeTrustSaver(failing: true))
        let connection = await rig.connect()
        await rig.receive(.connectionEstablished, on: connection)
        await rig.receive(.helloAckReceived(Fixture.ack(.pairingRequired, nonce: Fixture.nonce)), on: connection)
        rig.driver.submit(.pinSubmitted(Fixture.pin))
        let paired = PairResult(ok: true, pairingToken: Fixture.token, attemptsLeft: 3)
        await rig.receive(.pairResultReceived(paired), on: connection)
        let update = await rig.next { $0.event == .trustStoreFailed }
        #expect(update != nil)
    }

    @Test func stopRequestSaysByeThenClosesTheConnection() async {
        var rig = Rig()
        let connection = await rig.connect()
        await rig.receive(.connectionEstablished, on: connection)
        await rig.receive(.helloAckReceived(Fixture.ack(.ok)), on: connection)
        rig.driver.submit(.stopRequested)
        let update = await rig.next { $0.event == .stopRequested }
        #expect(update?.state == .idle)
        #expect(connection.sent.last == .sendBye(.user))
        #expect(connection.closeCount == 1)
    }

    @Test func failedSendBecomesADisconnect() async {
        var rig = Rig()
        let connection = await rig.connect()
        connection.makeSendsFail()
        await rig.receive(.connectionEstablished, on: connection)
        let update = await rig.next { $0.event == .disconnected }
        #expect(update?.state == .failed(.connection))
    }

    @Test func aConnectionLeftOpenByAFailureCannotSpeakAfterANewConnect() async {
        var rig = Rig()
        let first = await rig.connect()
        await rig.receive(.connectionFailed, on: first)
        rig.driver.submit(.connectRequested(Fixture.tv))
        await rig.next { $0.event == .connectRequested(Fixture.tv) }
        first.push(.connectionEstablished)
        rig.connector.connections[1].push(.connectionFailed)
        let update = await rig.next { $0.event == .connectionEstablished || $0.event == .connectionFailed }
        #expect(update?.event == .connectionFailed)
        #expect(update?.state == .failed(.connection))
    }

    @Test func eventsOfAnOldConnectionAreIgnoredAfterANewConnect() async {
        var rig = Rig()
        let first = await rig.connect()
        rig.driver.submit(.stopRequested)
        await rig.next { $0.event == .stopRequested }
        rig.driver.submit(.connectRequested(Fixture.tv))
        await rig.next { $0.event == .connectRequested(Fixture.tv) }
        first.push(.connectionEstablished)
        rig.connector.connections[1].push(.connectionFailed)
        let update = await rig.next { $0.event == .connectionEstablished || $0.event == .connectionFailed }
        #expect(update?.event == .connectionFailed)
    }
}
