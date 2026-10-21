import CastDomain
import CastProtocol
import Darwin
import Foundation
import Network
import Testing
@testable import CastInfrastructure

/// A plain UDP socket on 127.0.0.1 standing in for the TV's media port.
private final class UDPLoopbackReceiver: @unchecked Sendable {
    let port: UInt16
    private let fd: Int32

    init() throws {
        fd = socket(AF_INET, SOCK_DGRAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let socketFd = fd
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                bind(socketFd, raw, length) == 0 && getsockname(socketFd, raw, &length) == 0
            }
        }
        guard socketFd >= 0, bound else { throw LoopbackError(description: "UDP bind failed") }
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(socketFd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        port = UInt16(bigEndian: address.sin_port)
    }

    /// The next `count` datagrams, each as received; throws after 5 s without one.
    func receive(_ count: Int) async throws -> [Data] {
        let socketFd = fd
        return try await Task.detached {
            try (0..<count).map { _ in
                var buffer = [UInt8](repeating: 0, count: 65_536)
                let received = recv(socketFd, &buffer, buffer.count, 0)
                guard received >= 0 else { throw LoopbackError(description: "no datagram within 5 s") }
                return Data(buffer[0..<received])
            }
        }.value
    }

    deinit {
        close(fd)
    }
}

private func bytes(_ count: Int, seed: UInt8) -> Data {
    Data((0..<count).map { UInt8(truncatingIfNeeded: $0) &+ seed })
}

@Suite(.timeLimit(.minutes(1))) struct UDPMediaSenderTests {
    @Test func mediaGoesOutOverUDPMarkedAsInteractiveVideo() {
        let parameters = UDPMediaSetup.parameters()

        #expect(parameters.defaultProtocolStack.transportProtocol is NWProtocolUDP.Options)
        #expect(parameters.serviceClass == .interactiveVideo)
    }

    /// Freshness over completeness (ADR-002): a refused or full socket loses this frame only;
    /// the receiver asks for a keyframe.
    @Test(arguments: [
        (NWError.posix(.ECONNREFUSED), true),
        (.posix(.ENOBUFS), true),
        (.posix(.EHOSTUNREACH), true),
        (.posix(.ENETUNREACH), true),
        (.posix(.ECANCELED), false),
        (.posix(.EINVAL), false),
    ])
    func onlyErrorsThatCostOneFrameAreSurvived(error: NWError, survived: Bool) {
        #expect(UDPMediaSetup.isTransient(error) == survived)
    }

    @Test func aFramesDatagramsArriveInOrderAndIntact() async throws {
        let receiver = try UDPLoopbackReceiver()
        let sender = UDPMediaSender(host: "127.0.0.1", port: receiver.port)
        defer { sender.close() }
        let datagrams = [bytes(1200, seed: 1), bytes(1200, seed: 2), bytes(17, seed: 3)]

        try await sender.send(datagrams)

        #expect(try await receiver.receive(3) == datagrams)
    }

    @Test func aPacketizedKeyframeArrivesInDatagramsOfAtMost1200Bytes() async throws {
        let receiver = try UDPLoopbackReceiver()
        let sender = UDPMediaSender(host: "127.0.0.1", port: receiver.port)
        defer { sender.close() }
        var packetizer = H264VideoPacketizer()
        let idr = Data([0, 0, 0x13, 0x88]) + bytes(5000, seed: 0x65)
        let frame = EncodedFrame(
            data: idr, nalLengthSize: 4, isKeyframe: true, parameterSets: [Data([0x67, 1]), Data([0x68, 2])],
            presentationTimeUs: 0)
        let datagrams = try packetizer.datagrams(for: frame)

        try await sender.send(datagrams)
        let received = try await receiver.receive(datagrams.count)

        #expect(received.allSatisfy { $0.count <= 1200 })
        #expect(try received.map { try MediaPacket.decode($0).header.fragmentIndex } == Array(0..<UInt16(datagrams.count)))
    }

    /// A large frame (an IDR) leaves in chunks of 64 datagrams about 1 ms apart, still complete
    /// and in order: 200 datagrams are 4 chunks, so at least 3 pauses.
    @Test func aLargeFrameIsPacedInChunksAndArrivesComplete() async throws {
        let receiver = try UDPLoopbackReceiver()
        let sender = UDPMediaSender(host: "127.0.0.1", port: receiver.port)
        defer { sender.close() }
        let datagrams = (0..<200).map { bytes(1200, seed: UInt8(truncatingIfNeeded: $0)) }

        let started = ContinuousClock.now
        try await sender.send(datagrams)
        let elapsed = ContinuousClock.now - started

        #expect(elapsed >= SendSchedule.pauseBetweenChunks * 3)
        #expect(try await receiver.receive(200) == datagrams)
    }

    /// A frame of exactly one chunk arrives whole and in order. That it leaves without a pause
    /// is SendSchedule's (one chunk, SendScheduleTests); timing it here would be flaky on CI.
    @Test func aFrameOfOneFullChunkArrivesWholeAndInOrder() async throws {
        let receiver = try UDPLoopbackReceiver()
        let sender = UDPMediaSender(host: "127.0.0.1", port: receiver.port)
        defer { sender.close() }
        let datagrams = (0..<64).map { bytes(100, seed: UInt8(truncatingIfNeeded: $0)) }

        try await sender.send(datagrams)

        #expect(try await receiver.receive(64) == datagrams)
    }

    @Test func anEmptyFrameSendsNothing() async throws {
        let receiver = try UDPLoopbackReceiver()
        let sender = UDPMediaSender(host: "127.0.0.1", port: receiver.port)
        defer { sender.close() }

        try await sender.send([])
        try await sender.send([bytes(3, seed: 9)])

        #expect(try await receiver.receive(1) == [bytes(3, seed: 9)])
    }

    @Test func aClosedSenderRefusesToSend() async throws {
        let receiver = try UDPLoopbackReceiver()
        let sender = UDPMediaSender(host: "127.0.0.1", port: receiver.port)

        sender.close()

        await #expect(throws: MediaSenderError.closed) {
            try await sender.send([bytes(3, seed: 0)])
        }
    }
}
