import CastDomain
import CastProtocol
import Foundation
import Testing
@testable import CastInfrastructure

/// Loopback integration tests: the connector speaks the session's vocabulary over a real socket.
@Suite(.timeLimit(.minutes(1))) struct NWControlConnectorTests {
    private func endpoint(_ listener: LoopbackListener) -> Endpoint {
        .hostPort(host: "127.0.0.1", port: listener.port)
    }

    @Test func reportsTheConnectionAsASessionEvent() async throws {
        let listener = try await LoopbackListener.start()
        let connection = NWControlConnector().open(endpoint(listener))
        var events = connection.events().makeAsyncIterator()

        #expect(await events.next() == .connectionEstablished)
        connection.close()
    }

    @Test func aRefusedConnectionIsAConnectionFailure() async throws {
        let refusing = try RefusingPort()
        let connection = NWControlConnector().open(.hostPort(host: "127.0.0.1", port: refusing.port))
        var events = connection.events().makeAsyncIterator()

        #expect(await events.next() == .connectionFailed)
        withExtendedLifetime(refusing) {}
    }

    @Test func receivedFramesArriveAsSessionEvents() async throws {
        let listener = try await LoopbackListener.start()
        let connection = NWControlConnector().open(endpoint(listener))
        var events = connection.events().makeAsyncIterator()
        _ = await events.next()
        let peer = try await listener.nextPeer()

        try await peer.send(ControlFrameCodec.encode(.ping(PingPayload(t: 42))))

        #expect(await events.next() == .pingReceived(t: 42))
        connection.close()
    }

    @Test func frameEffectsGoOutAsControlFrames() async throws {
        let listener = try await LoopbackListener.start()
        let connection = NWControlConnector().open(endpoint(listener))
        var events = connection.events().makeAsyncIterator()
        _ = await events.next()
        let peer = try await listener.nextPeer()

        try await connection.send(.sendPing(t: 7))
        try await connection.send(.hidePinPrompt)
        connection.close()

        var decoder = ControlFrameDecoder()
        let frames = decoder.feed(try await peer.readToEnd()).map { try? $0.get() }
        #expect(frames == [.ping(PingPayload(t: 7))])
    }

    /// A Bonjour TV is reached through a service name; the media needs the address behind it.
    @Test func anEstablishedConnectionReportsTheAddressItReached() async throws {
        let listener = try await LoopbackListener.start()
        let connection = NWControlConnector().open(endpoint(listener))
        var events = connection.events().makeAsyncIterator()
        _ = await events.next()

        #expect(connection.resolvedPeer()?.host == "127.0.0.1")
        connection.close()
    }

    @Test func aConnectionThatNeverConnectedHasNoPeerYet() async throws {
        let refusing = try RefusingPort()
        let connection = NWControlConnector().open(.hostPort(host: "127.0.0.1", port: refusing.port))
        var events = connection.events().makeAsyncIterator()
        _ = await events.next()

        #expect(connection.resolvedPeer() == nil)
        withExtendedLifetime(refusing) {}
    }
}
