import Foundation

/// How one frame's datagrams are paced onto the network. A 1080p IDR is hundreds of datagrams;
/// sent in one burst it overruns access-point queues, and the losses cost another IDR.
public enum SendSchedule {
    public static let maxDatagramsPerChunk = 64
    /// No pause: a 1 ms sleep between batches stretched to 10-20 ms on macOS and held the whole
    /// video pipeline (an IDR of ~900 datagrams took ~280 ms to leave), stalling the TV picture.
    public static let pauseBetweenChunks = Duration.zero

    /// Index ranges of the datagrams sent together, in order; consecutive chunks are
    /// `pauseBetweenChunks` apart.
    public static func chunks(count: Int) -> [Range<Int>] {
        stride(from: 0, to: count, by: maxDatagramsPerChunk).map { start in
            start..<min(start + maxDatagramsPerChunk, count)
        }
    }
}
