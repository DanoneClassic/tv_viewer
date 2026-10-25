import Foundation

/// Domain view of a RECEIVER_REPORT (docs/protocol.md section 5.1).
public struct ReceiverReport: Sendable, Equatable {
    public let received: Int
    public let lost: Int
    public let lateFrames: Int
    /// Mean deviation of frame arrival from the frame interval, ms; 0 when nothing was rendered (§4.8).
    public let jitterMs: Int
    /// Mean time from a frame's last fragment to its render, ms; 0 when nothing was rendered (§4.8).
    public let decodeMs: Int

    public init(received: Int, lost: Int, lateFrames: Int, jitterMs: Int = 0, decodeMs: Int = 0) {
        self.received = received
        self.lost = lost
        self.lateFrames = lateFrames
        self.jitterMs = jitterMs
        self.decodeMs = decodeMs
    }
}

/// Adaptive bitrate (AIMD) driven by receiver reports. A value type: the caller owns the state
/// and sends STREAM_RECONFIGURE whenever `handle` returns a new bitrate.
public struct BitrateController: Sendable, Equatable {
    public static let floorBitrate = 2_000_000
    static let increaseStep = 1_000_000
    static let cleanReportsForIncrease = 3

    public private(set) var bitrate: Int
    private let maxBitrate: Int
    private var cleanStreak = 0

    public init(bitrate: Int, profile: StreamProfile) {
        self.init(bitrate: bitrate, maxBitrate: profile.maxBitrate)
    }

    /// `maxBitrate` is the ceiling of the negotiated stream (its profile's).
    init(bitrate: Int, maxBitrate: Int) {
        self.maxBitrate = maxBitrate
        self.bitrate = min(max(bitrate, Self.floorBitrate), maxBitrate)
    }

    /// Returns the new bitrate when it changed, `nil` otherwise.
    @discardableResult
    public mutating func handle(_ report: ReceiverReport) -> Int? {
        let total = report.received + report.lost
        guard total > 0 else { return nil }
        let previous = bitrate
        if report.lost * 100 > 2 * total || report.lateFrames > 0 {
            cleanStreak = 0
            // Heavy loss means the receiver is overrun, not mildly congested: back off at once.
            let heavy = report.lost * 100 > 10 * total
            bitrate = max(Self.floorBitrate, heavy ? bitrate / 2 : bitrate * 8 / 10)
        } else if report.lost == 0 {
            cleanStreak += 1
            if cleanStreak == Self.cleanReportsForIncrease {
                cleanStreak = 0
                bitrate = min(maxBitrate, bitrate + Self.increaseStep)
            }
        } else {
            cleanStreak = 0
        }
        return bitrate == previous ? nil : bitrate
    }
}
