import CastDomain
import CastProtocol
import Foundation
import Network
import Testing
@testable import CastInfrastructure

private let hello = ControlMessage.hello(HelloPayload(protocolVersion: 1, deviceId: "mac-1", deviceName: "Mac", pairingToken: nil))
private let ping = ControlMessage.ping(PingPayload(t: 42))
private let bye = ControlMessage.bye(ByePayload(reason: .protocolError))

/// A channel connected to a fresh loopback listener, plus the listener's accepted peer.
private struct Connected {
    let listener: LoopbackListener
    let channel: NWControlChannel
    let peer: LoopbackPeer
    var events: AsyncStream<ControlChannelEvent>.AsyncIterator

    static func open() async throws -> Connected {
        let listener = try await LoopbackListener.start()
        let channel = NWControlChannel(endpoint: .hostPort(host: "127.0.0.1", port: listener.port))
        var events = channel.start().makeAsyncIterator()
        let first = await events.next()
        try #require(first == .connected)
        let peer = try await listener.nextPeer()
        return Connected(listener: listener, channel: channel, peer: peer, events: events)
    }

    mutating func next() async -> ControlChannelEvent? {
        await events.next()
    }

    /// The events left until the stream ends.
    mutating func rest() async -> [ControlChannelEvent] {
        var remaining: [ControlChannelEvent] = []
        while let event = await events.next() { remaining.append(event) }
        return remaining
    }
}

/// Loopback integration tests against a real NWListener on 127.0.0.1 (ephemeral port).
@Suite(.timeLimit(.minutes(1))) struct NWControlChannelTests {
    @Test func connectsToAListeningReceiver() async throws {
        let link = try await Connected.open()

        link.channel.close()
    }

    /// The peer is captured before `connected` is emitted, so a session reacting to the event can ask.
    @Test func thePeerIsKnownWhenTheConnectedEventArrives() async throws {
        let link = try await Connected.open()

        #expect(link.channel.resolvedPeer()?.host == "127.0.0.1")
        link.channel.close()
    }

    @Test func thereIsNoPeerBeforeTheConnectionIsReady() async throws {
        let listener = try await LoopbackListener.start()
        let channel = NWControlChannel(endpoint: .hostPort(host: "127.0.0.1", port: listener.port))

        #expect(channel.resolvedPeer() == nil)
    }

    @Test func tcpNoDelayIsSetOnTheConnection() async throws {
        let link = try await Connected.open()
        let tcp = link.channel.transportOptions as? NWProtocolTCP.Options

        #expect(tcp?.noDelay == true)
        link.channel.close()
    }

    /// Decoded rather than compared byte for byte: JSONEncoder does not promise a key order.
    @Test func sentMessagesArriveAsCodecFrames() async throws {
        let link = try await Connected.open()

        try await link.channel.send(hello)
        try await link.channel.send(ping)
        link.channel.close()

        var decoder = ControlFrameDecoder()
        let frames = decoder.feed(try await link.peer.readToEnd()).map { try? $0.get() }
        #expect(frames == [hello, ping])
    }

    @Test func aFrameWrittenByteByByteArrivesAsOneMessage() async throws {
        var link = try await Connected.open()

        for byte in ControlFrameCodec.encode(ping) {
            try await link.peer.send(Data([byte]))
            try await Task.sleep(for: .milliseconds(2))
        }

        #expect(await link.next() == .received(ping))
        link.channel.close()
    }

    @Test func severalFramesInOneWriteArriveInOrder() async throws {
        var link = try await Connected.open()
        let pong = ControlMessage.pong(PongPayload(t: 42))

        try await link.peer.send(ControlFrameCodec.encode(ping) + ControlFrameCodec.encode(pong) + ControlFrameCodec.encode(ping))

        #expect(await link.next() == .received(ping))
        #expect(await link.next() == .received(pong))
        #expect(await link.next() == .received(ping))
        link.channel.close()
    }

    @Test func anOversizeFrameIsReportedAndTheChannelCanStillSayBye() async throws {
        var link = try await Connected.open()
        try await link.peer.send(Data([0x00, 0x01, 0x00, 0x01, 0x30]) + ControlFrameCodec.encode(ping))

        #expect(await link.next() == .malformed(.oversize))

        try await link.channel.send(bye)
        link.channel.close()
        #expect(try await link.peer.readToEnd() == ControlFrameCodec.encode(bye))
        #expect(await link.rest() == [])
    }

    @Test func thePeerClosingInOrderIsReportedAfterItsLastFrame() async throws {
        var link = try await Connected.open()

        try await link.peer.send(ControlFrameCodec.encode(ping))
        link.peer.close()

        #expect(await link.rest() == [.received(ping), .disconnected(.peerClosed)])
    }

    @Test func closingOnPurposeFlushesPendingFramesThenEndsTheStream() async throws {
        var link = try await Connected.open()

        try await link.channel.send(bye)
        link.channel.close()

        #expect(try await link.peer.readToEnd() == ControlFrameCodec.encode(bye))
        #expect(await link.rest() == [])
    }

    /// Enough queued data to fill the socket buffers, so closing must wait for it to drain.
    @Test func closingRightAfterManySendsStillDeliversEveryByte() async throws {
        var link = try await Connected.open()
        let big = ControlMessage.unknown(type: 0x55, payload: Data("\"\(String(repeating: "x", count: 60_000))\"".utf8))
        let frame = ControlFrameCodec.encode(big)
        let count = 64
        let channel = link.channel

        let sends = (0..<count).map { _ in Task { try? await channel.send(big) } }
        try await Task.sleep(for: .milliseconds(20))
        channel.close()

        let received = try await link.peer.readToEnd()
        for send in sends { await send.value }
        #expect(received.count == frame.count * count)
        #expect(await link.rest() == [])
    }

    @Test func aPeerResetIsReportedAsFailed() async throws {
        let peer = try ResettingPeer()
        let channel = NWControlChannel(endpoint: .hostPort(host: "127.0.0.1", port: peer.port))
        var events = channel.start().makeAsyncIterator()

        try await peer.acceptAndReset()

        #expect(await events.next() == .connected)
        #expect(await events.next() == .disconnected(.failed))
        #expect(await events.next() == nil)
    }

    @Test func nobodyListeningReportsConnectFailed() async throws {
        let refusing = try RefusingPort()
        let channel = NWControlChannel(endpoint: .hostPort(host: "127.0.0.1", port: refusing.port))

        var received: [ControlChannelEvent] = []
        for await event in channel.start() { received.append(event) }

        #expect(received == [.connectFailed])
        withExtendedLifetime(refusing) {}
    }

    @Test func abandoningTheEventStreamClosesTheConnection() async throws {
        let listener = try await LoopbackListener.start()
        let channel = NWControlChannel(endpoint: .hostPort(host: "127.0.0.1", port: listener.port))

        await Task {
            for await event in channel.start() where event == .connected { break }
        }.value

        let peer = try await listener.nextPeer()
        #expect(try await peer.readToEnd() == Data())
    }

    @Test func sendingAfterCloseFails() async throws {
        var link = try await Connected.open()
        link.channel.close()
        _ = await link.rest()

        await #expect(throws: ControlChannelError.sendFailed) {
            try await link.channel.send(ping)
        }
    }
}
