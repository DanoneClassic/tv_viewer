import Foundation

/// Decides whether the next frame handed to the encoder must be an IDR (docs/protocol.md §5.4).
/// The periodic keyframe is the encoder's own setting; this covers the first frame and
/// KEYFRAME_REQUEST.
///
/// Times are milliseconds of one monotonic clock (`MonotonicClock.nowMs()`), used for both the
/// request and the encoder output, so the hold-off is measured on one time line.
public struct KeyframeScheduler: Sendable, Equatable {
    /// About an IDR's transfer over Wi-Fi plus its decode on a slow TV: until then the TV cannot
    /// have judged the IDR, so a request is about an older loss the IDR already repairs.
    public static let defaultHoldOffMs: Int64 = 600

    /// True until a keyframe actually comes out of the encoder.
    public private(set) var forcesNextFrame = true
    private let holdOffMs: Int64
    private var lastKeyframeAtMs: Int64?

    public init(holdOffMs: Int64 = Self.defaultHoldOffMs) {
        self.holdOffMs = holdOffMs
    }

    /// KEYFRAME_REQUEST received at `nowMs`.
    public mutating func request(atMs nowMs: Int64) {
        if let lastKeyframeAtMs, nowMs - lastKeyframeAtMs < holdOffMs { return }
        forcesNextFrame = true
    }

    /// Called for every frame the encoder emits; a dropped frame emits nothing.
    public mutating func encoded(isKeyframe: Bool, atMs nowMs: Int64) {
        guard isKeyframe else { return }
        forcesNextFrame = false
        lastKeyframeAtMs = nowMs
    }
}
