import Foundation

/// How one frame's datagrams are paced onto the network. A 1080p IDR is hundreds of datagrams;
/// sent in one burst it overruns access-point queues, and the losses cost another IDR.
public enum SendSchedule {
    public static let maxDatagramsPerChunk = 64
    public static let pauseBetweenChunks = Duration.milliseconds(1)

    /// Index ranges of the datagrams sent together, in order; consecutive chunks are
    /// `pauseBetweenChunks` apart.
    public static func chunks(count: Int) -> [Range<Int>] {
        stride(from: 0, to: count, by: maxDatagramsPerChunk).map { start in
            start..<min(start + maxDatagramsPerChunk, count)
        }
    }
}
