import CastDomain
import Foundation
import Testing
import TestSupport

/// T8.6: the driver writes every update that did something to the session log.
@Suite struct SessionDriverLogTests {
    @Test func everyUpdateThatDidSomethingIsLoggedInOrder() async {
        let log = FakeSessionLog()
        let session = SenderSession(
            identity: Fixture.identity, trustStore: InMemoryTrustStore(), proofSigner: FakePairingProofSigner(), clock: FakeClock())
        let driver = SessionDriver(session: session, connector: FakeControlConnector(), trustSaver: FakeTrustSaver(), log: log)
        var updates = driver.updates.makeAsyncIterator()

        driver.submit(.tick)
        driver.submit(.connectRequested(Fixture.tv))
        driver.submit(.stopRequested)
        for _ in 0..<3 { _ = await updates.next() }

        #expect(log.entries.map(\.message) == [
            "connectRequested: idle -> connecting [openConnection]",
            "stopRequested: connecting -> idle [closeConnection]",
        ])
    }
}
