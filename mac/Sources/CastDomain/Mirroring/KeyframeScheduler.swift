import Foundation

/// What a KEYFRAME_REQUEST leads to (docs/protocol.md §5.4).
public enum KeyframeRequestOutcome: Sendable, Equatable {
    /// The next frame is forced.
    case now
    /// Inside the hold-off after an IDR: the keyframe is forced once the hold-off ends at
    /// `untilMs`; call `holdOffEnded()` then.
    case deferred(untilMs: Int64)
    /// A deferred request is already waiting for the end of this hold-off; this one joins it.
    case alreadyDeferred
}

/// Decides whether the next frame handed to the encoder must be an IDR (docs/protocol.md §5.4).
/// The periodic keyframe is the encoder's own setting; this covers the first frame and
/// KEYFRAME_REQUEST.
///
/// Times are milliseconds of one monotonic clock (`MonotonicClock.nowMs()`), used for both the
/// request and the encoder output, so the hold-off is measured on one time line.
public struct KeyframeScheduler: Sendable, Equatable {
    /// About an IDR's transfer over Wi-Fi plus its decode on a slow TV: until then the TV cannot
    /// have judged the IDR, so forcing another one at once only feeds a keyframe storm.
    public static let defaultHoldOffMs: Int64 = 600

    /// True until a keyframe actually comes out of the encoder.
    public private(set) var forcesNextFrame = true
    private let holdOffMs: Int64
    private var lastKeyframeAtMs: Int64?
    private var deferred = false

    public init(holdOffMs: Int64 = Self.defaultHoldOffMs) {
        self.holdOffMs = holdOffMs
    }

    /// KEYFRAME_REQUEST received at `nowMs`.
    public mutating func request(atMs nowMs: Int64) -> KeyframeRequestOutcome {
        if deferred { return .alreadyDeferred }
        if let lastKeyframeAtMs, nowMs - lastKeyframeAtMs < holdOffMs {
            deferred = true
            return .deferred(untilMs: lastKeyframeAtMs + holdOffMs)
        }
        forcesNextFrame = true
        return .now
    }

    /// The hold-off a `.deferred` outcome named is over: its keyframe is forced now.
    public mutating func holdOffEnded() {
        guard deferred else { return }
        deferred = false
        forcesNextFrame = true
    }

    /// Called for every frame the encoder emits; a dropped frame emits nothing.
    public mutating func encoded(isKeyframe: Bool, atMs nowMs: Int64) {
        guard isKeyframe else { return }
        forcesNextFrame = false
        lastKeyframeAtMs = nowMs
    }
}
