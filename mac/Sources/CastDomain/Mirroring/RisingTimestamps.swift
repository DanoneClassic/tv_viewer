import Foundation

/// Keeps the presentation times handed to the encoder strictly rising: a frame captured no later
/// than the previous one (a redelivered frame) is stamped one microsecond after it.
public struct RisingTimestamps: Sendable, Equatable {
    private var last: Int64?

    public init() {}

    public mutating func stamp(_ capturedUs: Int64) -> Int64 {
        let stamped = last.map { max(capturedUs, $0 + 1) } ?? capturedUs
        last = stamped
        return stamped
    }
}
