import Foundation

/// Re-blocks capture buffers of any size into the wire's 5 ms packets (docs/protocol.md §3.3):
/// exactly 240 frames each, tagged with the index of their first sample.
///
/// The index is a running count of the frames sent, never recomputed from capture timestamps, so
/// it cannot drift. Each buffer still says where it starts in capture time (`startFrame`), and
/// that is compared with the count to notice a capture that dropped or repeated audio:
/// - within 10 ms either way: timing noise, the count rules;
/// - a hole of 10..100 ms: filled with silence, so what follows keeps its place in time;
/// - an overlap of 10..100 ms: the repeated frames are cut off the front;
/// - anything further apart is a restart, not a glitch: no silence is invented, the half-built
///   chunk is dropped and the count jumps to the buffer's start.
public struct AudioChunker: Sendable {
    /// One packet's worth: 5 ms at 48 kHz.
    public static let framesPerChunk = 240
    /// 10 ms at 48 kHz.
    static let toleranceFrames: Int64 = 480
    /// 100 ms at 48 kHz.
    static let maxGapFrames: Int64 = 4_800

    public struct Chunk: Sendable, Equatable {
        /// Index of the first frame, the packet's timestamp.
        public let startFrame: Int64
        /// Interleaved S16LE, `framesPerChunk` frames.
        public let payload: Data

        public init(startFrame: Int64, payload: Data) {
            self.startFrame = startFrame
            self.payload = payload
        }
    }

    private let bytesPerFrame: Int
    private var pending = Data()
    /// Index of the first pending frame (or of the next one when none is pending); nil until the first buffer.
    private var pendingStart: Int64?

    public init(channels: Int) {
        bytesPerFrame = channels * MemoryLayout<Int16>.size
    }

    /// Adds interleaved S16LE frames that begin at capture index `startFrame`; returns the chunks
    /// that became complete, in order. A trailing partial frame is ignored.
    public mutating func append(_ pcm: Data, startFrame: Int64) -> [Chunk] {
        let whole = pcm.prefix(pcm.count / bytesPerFrame * bytesPerFrame)
        pending.append(aligned(Data(whole), at: startFrame))
        return drain()
    }

    private var pendingFrames: Int64 {
        Int64(pending.count / bytesPerFrame)
    }

    /// The part of `pcm` to append to the pending frames, preceded by silence or without its
    /// repeated front, or all of it after a restart.
    private mutating func aligned(_ pcm: Data, at start: Int64) -> Data {
        guard let first = pendingStart else {
            pendingStart = start
            return pcm
        }
        let gap = start - (first + pendingFrames)
        if abs(gap) > Self.maxGapFrames {
            pending.removeAll()
            pendingStart = start
            return pcm
        }
        if gap <= -Self.toleranceFrames { return Data(pcm.dropFirst(Int(-gap) * bytesPerFrame)) }
        if gap >= Self.toleranceFrames { return Data(repeating: 0, count: Int(gap) * bytesPerFrame) + pcm }
        return pcm
    }

    private mutating func drain() -> [Chunk] {
        let chunkBytes = Self.framesPerChunk * bytesPerFrame
        var chunks: [Chunk] = []
        while let first = pendingStart, pending.count >= chunkBytes {
            chunks.append(Chunk(startFrame: first, payload: Data(pending.prefix(chunkBytes))))
            pending = Data(pending.dropFirst(chunkBytes))
            pendingStart = first + Int64(Self.framesPerChunk)
        }
        return chunks
    }
}
