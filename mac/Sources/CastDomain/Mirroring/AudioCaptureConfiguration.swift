import Foundation

/// What the system-audio capture is asked for (T5.1), as plain data: the adapter copies it into
/// SCStreamConfiguration and decides nothing itself.
public struct AudioCaptureConfiguration: Sendable, Equatable {
    public let sampleRate: Int
    public let channels: Int
    /// The app's own sounds (notification chimes) are not part of the mirrored audio.
    public let excludesCurrentProcessAudio: Bool

    public init(for audio: AudioConfig) {
        sampleRate = audio.sampleRate
        channels = audio.channels
        excludesCurrentProcessAudio = true
    }
}
