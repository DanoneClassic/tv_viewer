import Foundation

/// The audio stream's send side of docs/protocol.md §3.3: Float32 planar capture buffers in,
/// 5 ms PCM datagrams out (stream 1, flags 0, one fragment, timestamp = index of the first sample).
/// Owns the stream's chunker and its sequence and frameId counters, so one instance serves one stream.
public struct AudioPacketizer: Sendable {
    public static let sampleRate = 48_000
    public static let channels = 2
    static let microsPerSecond: Int64 = 1_000_000

    private var chunker = AudioChunker(channels: channels)
    private var packetizer: Packetizer
    /// Capture time of the first buffer; sample indexes count from it.
    private var basePresentationTimeUs: Int64?

    public init(firstSequence: UInt16 = 0) {
        packetizer = Packetizer(nextSequence: firstSequence)
    }

    /// The datagrams that `buffer` completes, in send order; none while less than 5 ms is gathered,
    /// and none for a buffer that is not 2-channel. `presentationTimeUs` is the capture time of its first frame.
    public mutating func datagrams(planar buffer: [[Float]], presentationTimeUs: Int64) -> [Data] {
        guard buffer.count == Self.channels else { return [] }
        let base = basePresentationTimeUs ?? presentationTimeUs
        basePresentationTimeUs = base
        let chunks = chunker.append(
            PCMConverter.s16leInterleaved(planar: buffer),
            startFrame: Self.frameIndex(elapsedUs: presentationTimeUs - base))
        return chunks.flatMap { chunk in
            packetizer.packetize(chunk.payload).map { fragment in
                MediaPacket(
                    header: MediaPacketHeader(
                        stream: .audio,
                        sequence: fragment.sequence,
                        frameId: fragment.frameId,
                        timestamp: UInt32(truncatingIfNeeded: chunk.startFrame),
                        fragmentIndex: fragment.fragmentIndex,
                        fragmentCount: fragment.fragmentCount),
                    payload: fragment.payload
                ).encode()
            }
        }
    }

    /// Frames elapsed after `elapsedUs`, rounded to the nearest (half away from zero).
    static func frameIndex(elapsedUs: Int64) -> Int64 {
        let scaled = elapsedUs * Int64(sampleRate)
        let half = microsPerSecond / 2
        return (scaled + (scaled < 0 ? -half : half)) / microsPerSecond
    }
}
