import Foundation

/// Screen and sound as one `MirroringStream` (T5.1). The two run side by side, each on its own
/// path, so neither waits for the other. The screen decides how long the stream lives: when it
/// fails, the stream fails and the sound is stopped with it. The sound is a companion: when its
/// capture fails, the screen keeps going without it, and the stream announces the loss (T6.1)
/// so the user is told instead of wondering why the TV is silent.
public struct AudioMirroringStream: MirroringStream {
    public let notices: AsyncStream<StreamNotice>
    private let announce: AsyncStream<StreamNotice>.Continuation
    private let video: any MirroringStream
    private let audio: any AudioStreaming

    public init(video: any MirroringStream, audio: any AudioStreaming) {
        self.video = video
        self.audio = audio
        (notices, announce) = AsyncStream.makeStream(of: StreamNotice.self)
    }

    public func run() async throws {
        defer { announce.finish() }
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { [audio, announce] in
                // The cancellation that follows the video's end, or the caller's, is not a failure;
                // any other end of the audio is.
                do {
                    try await audio.run()
                } catch where Task.isCancelled {
                    return
                } catch {
                    announce.yield(.audioFailed)
                    return
                }
                if !Task.isCancelled { announce.yield(.audioFailed) }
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
