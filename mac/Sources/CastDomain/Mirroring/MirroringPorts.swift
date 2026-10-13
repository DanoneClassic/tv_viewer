import Foundation

/// Turns encoded access units into media datagrams (docs/protocol.md §3: Annex-B, fragments,
/// headers). The adapter wraps CastProtocol, which the domain may not import. It owns the
/// stream's counters, so it is called one frame at a time, in order.
public protocol VideoPacketizing: Sendable {
    mutating func datagrams(for frame: EncodedFrame) throws -> [Data]
}

/// Sends media datagrams to the receiver's UDP port.
public protocol MediaSender: Sendable {
    /// Sends one frame's datagrams in order. Returns once they are handed to the network.
    func send(_ datagrams: [Data]) async throws

    func close()
}

public enum MirroringError: Error, Equatable, Sendable {
    /// The capture stopped although nobody asked it to.
    case captureEnded
}
