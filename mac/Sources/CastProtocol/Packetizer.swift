import Foundation

/// Splits access units into media-channel fragments (docs/protocol.md §3.1).
/// It owns the per-stream `sequence` and `frameId` counters; flags and
/// timestamp belong to the caller (see `MediaPacketHeader`).
public struct Packetizer: Sendable {
    /// 1200-byte datagram minus the 16-byte header.
    public static let maxPayload = 1184

    public struct Fragment: Sendable, Equatable {
        public let sequence: UInt16
        public let frameId: UInt32
        public let fragmentIndex: UInt16
        public let fragmentCount: UInt16
        public let payload: Data
    }

    public private(set) var nextSequence: UInt16
    public private(set) var nextFrameId: UInt32

    public init(nextSequence: UInt16 = 0, nextFrameId: UInt32 = 0) {
        self.nextSequence = nextSequence
        self.nextFrameId = nextFrameId
    }

    /// An empty frame yields no fragments and advances no counter.
    public mutating func packetize(_ frame: Data) -> [Fragment] {
        guard !frame.isEmpty else { return [] }
        let count = (frame.count + Self.maxPayload - 1) / Self.maxPayload
        let frameId = nextFrameId
        nextFrameId &+= 1
        return (0..<count).map { index in
            let start = frame.startIndex + index * Self.maxPayload
            let end = min(start + Self.maxPayload, frame.endIndex)
            let fragment = Fragment(
                sequence: nextSequence,
                frameId: frameId,
                fragmentIndex: UInt16(index),
                fragmentCount: UInt16(count),
                payload: frame.subdata(in: start..<end)
            )
            nextSequence &+= 1
            return fragment
        }
    }
}
