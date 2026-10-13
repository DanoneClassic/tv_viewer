import Foundation

/// Screen and sound as one `MirroringStream` (T5.1). The two run side by side, each on its own
/// path, so neither waits for the other. The screen decides how long the stream lives: when it
/// fails, the stream fails and the sound is stopped with it. The sound is a companion: when its
/// capture fails, the screen keeps going without it.
public struct AudioMirroringStream: MirroringStream {
    private let video: any MirroringStream
    private let audio: any AudioStreaming

    public init(video: any MirroringStream, audio: any AudioStreaming) {
        self.video = video
        self.audio = audio
    }

    public func run() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { [audio] in
                // Any end of the audio, a failure or the cancellation that follows the video's end,
                // is not the stream's end.
                try? await audio.run()
            }
            try await video.run()
            group.cancelAll()
        }
    }

    public func forceKeyframe() async {
        await video.forceKeyframe()
    }

    public func setBitrate(_ bitrate: Int) async throws {
        try await video.setBitrate(bitrate)
    }
}
