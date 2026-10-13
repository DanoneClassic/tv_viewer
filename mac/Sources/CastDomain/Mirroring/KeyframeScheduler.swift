import Foundation

/// Decides whether the next frame handed to the encoder must be an IDR (docs/protocol.md §5.4).
/// The periodic 10 s keyframe is the encoder's own setting; this covers the first frame and
/// KEYFRAME_REQUEST.
public struct KeyframeScheduler: Sendable, Equatable {
    /// True until a keyframe actually comes out of the encoder.
    public private(set) var forcesNextFrame = true

    public init() {}

    public mutating func request() {
        forcesNextFrame = true
    }

    /// Called for every frame the encoder emits; a dropped frame emits nothing.
    public mutating func encoded(isKeyframe: Bool) {
        if isKeyframe { forcesNextFrame = false }
    }
}
