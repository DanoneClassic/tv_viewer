import CastDomain
import Foundation
import Testing
import TestSupport

private struct Rig {
    let connector = FakeControlConnector()
    let driver: SessionDriver
    var updates: AsyncStream<SessionUpdate>.AsyncIterator

    init(autoStart: StreamAutoStart? = StreamAutoStart(profile: .lowLatency, display: FakeCaptureDisplay(Resolution(width: 1920, height: 1080)))) {
        let session = SenderSession(
            identity: Fixture.identity, trustStore: InMemoryTrustStore(), proofSigner: FakePairingProofSigner(), clock: FakeClock())
        driver = SessionDriver(
            session: session, connector: connector, trustSaver: FakeTrustSaver(), mirroring: FakeMirroringFactory(), autoStart: autoStart)
        updates = driver.updates.makeAsyncIterator()
    }

    @discardableResult
    mutating func next(where predicate: (SessionUpdate) -> Bool = { _ in true }) async -> SessionUpdate? {
        while let update = await updates.next() {
            if predicate(update) { return update }
        }
        return nil
    }

    mutating func submit(_ event: SenderEvent) async {
        driver.submit(event)
        await next { $0.event == event }
    }

    mutating func receive(_ event: SenderEvent) async {
        connector.connections[0].push(event)
        await next { $0.event == event }
    }

    /// Connected and handshaken; with an auto start, the stream is requested right away.
    mutating func connect() async {
        await submit(.connectRequested(Fixture.tv))
        await receive(.connectionEstablished)
        await receive(.helloAckReceived(Fixture.ack(.ok)))
    }

    var streamStarts: [SenderEffect] {
        connector.connections[0].sent.filter { if case .sendStreamStart = $0 { true } else { false } }
    }
}

/// "Start mirroring" (T6.1): after the TV stopped the stream the user would otherwise be stuck.
@Suite(.timeLimit(.minutes(1)))
struct SessionDriverStartOnDemandTests {
    @Test func aStoppedStreamCanBeStartedAgain() async {
        var rig = Rig()
        await rig.connect()
        await rig.next { $0.event == .startRequested(Fixture.config) }
        await rig.receive(.streamStopReceived)

        rig.driver.submit(.startMirroringRequested)
        let update = await rig.next { $0.event == .startRequested(Fixture.config) }

        #expect(update?.state.streamingStart == Fixture.config)
        #expect(rig.streamStarts == [.sendStreamStart(Fixture.config), .sendStreamStart(Fixture.config)])
    }

    @Test func aRequestOutsideAReadyLinkDoesNothing() async {
        var rig = Rig()

        rig.driver.submit(.startMirroringRequested)
        rig.driver.submit(.connectRequested(Fixture.tv))
        let first = await rig.next()

        #expect(first?.event == .connectRequested(Fixture.tv))
    }

    @Test func aRunningStreamIsNotStartedASecondTime() async {
        var rig = Rig()
        await rig.connect()
        await rig.next { $0.event == .startRequested(Fixture.config) }

        rig.driver.submit(.startMirroringRequested)
        rig.driver.submit(.tick)
        let first = await rig.next()

        #expect(first?.event == .tick)
        #expect(rig.streamStarts.count == 1)
    }

    @Test func withoutAPlannerTheRequestDoesNothing() async {
        var rig = Rig(autoStart: nil)
        await rig.connect()

        rig.driver.submit(.startMirroringRequested)
        rig.driver.submit(.tick)
        let first = await rig.next()

        #expect(first?.event == .tick)
        #expect(rig.streamStarts.isEmpty)
    }
}

private extension SenderState {
    var streamingStart: StreamStart? {
        if case .streaming(_, let start) = self { return start }
        return nil
    }
}
