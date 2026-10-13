import CastDomain
import Foundation
import Testing
import TestSupport

/// A driver that follows the Mac's sleep and network notifications, for a TV paired before.
private struct SystemRig {
    let connector = FakeControlConnector()
    let power = FakeSystemPowerEvents()
    let network = FakeNetworkPathEvents()
    let driver: SessionDriver
    var updates: AsyncStream<SessionUpdate>.AsyncIterator

    init() {
        let session = SenderSession(
            identity: Fixture.identity,
            trustStore: InMemoryTrustStore(tokens: [Fixture.tv.id: Fixture.token]),
            proofSigner: FakePairingProofSigner(),
            clock: FakeClock()
        )
        driver = SessionDriver(
            session: session, connector: connector, trustSaver: FakeTrustSaver(), power: power, network: network)
        updates = driver.updates.makeAsyncIterator()
    }

    @discardableResult
    mutating func next(where predicate: (SessionUpdate) -> Bool) async -> SessionUpdate? {
        while let update = await updates.next() {
            if predicate(update) { return update }
        }
        return nil
    }

    mutating func streaming() async {
        driver.submit(.connectRequested(Fixture.tv))
        await next { $0.event == .connectRequested(Fixture.tv) }
        connector.connections[0].push(.connectionEstablished)
        connector.connections[0].push(.helloAckReceived(Fixture.ack(.ok)))
        await next { $0.event == .helloAckReceived(Fixture.ack(.ok)) }
        driver.submit(.startRequested(Fixture.config))
        await next { $0.event == .startRequested(Fixture.config) }
    }
}

@Suite(.timeLimit(.minutes(1))) struct SessionDriverSystemEventsTests {
    @Test func theMacGoingToSleepSaysByeToTheTv() async {
        var rig = SystemRig()
        await rig.streaming()

        rig.power.push(.willSleep)
        let update = await rig.next { $0.event == .systemWillSleep }

        #expect(update?.effects == [.stopMirroring, .sendBye(.user), .closeConnection])
        #expect(rig.connector.connections[0].sent.last == .sendBye(.user))
        #expect(rig.connector.connections[0].closeCount == 1)
    }

    @Test func theWakeReachesTheSession() async {
        var rig = SystemRig()
        await rig.streaming()
        rig.power.push(.willSleep)
        await rig.next { $0.event == .systemWillSleep }

        rig.power.push(.didWake)
        let update = await rig.next { $0.event == .systemDidWake }

        #expect(reconnection(update?.state ?? .idle)?.phase == .waiting(untilMs: 500))
    }

    @Test func networkPathsReachTheSession() async {
        var rig = SystemRig()
        let path = NetworkPath(isSatisfied: true, interfaces: ["en0"])

        rig.network.push(path)
        let update = await rig.next { $0.event == .networkPathUpdated(path) }

        #expect(update != nil)
    }

    /// The relay ends with the driver, so the notification observers are removed with it.
    @Test func aDriverThatIsGoneStopsFollowingTheNotifications() async {
        let power = FakeSystemPowerEvents()
        var driver: SessionDriver? = SessionDriver(
            session: SenderSession(
                identity: Fixture.identity, trustStore: InMemoryTrustStore(), proofSigner: FakePairingProofSigner(),
                clock: FakeClock()),
            connector: FakeControlConnector(), trustSaver: FakeTrustSaver(), power: power)
        #expect(driver != nil)

        driver = nil
        for _ in 0..<2_000 where !power.isDropped {
            try? await Task.sleep(for: .milliseconds(1))
        }

        #expect(power.isDropped)
    }
}
