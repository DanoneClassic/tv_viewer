import Foundation

/// Smoothed round-trip time to the receiver, measured from this Mac's own PING and the matching
/// PONG (docs/protocol.md §4.10): sample = now − t, EWMA with α = 1/8.
public struct RoundTripEstimator: Sendable, Equatable {
    public private(set) var smoothedMs: Double?
    /// The `t` of the newest accepted PONG; older or repeated ones are not samples of a new PING.
    private var lastSentAt: Int64?

    public init() {}

    public var roundedMs: Int? {
        smoothedMs.map { Int($0.rounded(.toNearestOrAwayFromZero)) }
    }

    /// Adds the PONG for the PING sent at `sentAt`, received at `now`. Returns false (and changes
    /// nothing) for a PONG from the future or not newer than the last accepted one.
    @discardableResult
    public mutating func record(sentAt: Int64, now: Int64) -> Bool {
        guard sentAt <= now, sentAt > (lastSentAt ?? Int64.min) else { return false }
        let sample = Double(now - sentAt)
        smoothedMs = smoothedMs.map { $0 + (sample - $0) / Self.smoothingDivisor } ?? sample
        lastSentAt = sentAt
        return true
    }

    /// α = 1/8.
    private static let smoothingDivisor = 8.0
}
