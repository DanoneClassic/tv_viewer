import Foundation

/// The layout part of reading a captured audio buffer, kept apart from CoreMedia so it is
/// unit-tested without a sample buffer.
enum PlanarAudio {
    /// One sample array per channel. `buffers` are the AudioBuffers of the list in order: one per
    /// channel when not `interleaved`, a single one holding frame after frame when it is.
    static func channels(from buffers: [[Float]], interleaved: Bool, channelCount: Int) -> [[Float]] {
        guard interleaved else { return Array(buffers.prefix(channelCount)) }
        guard let mixed = buffers.first, channelCount > 0 else { return [] }
        return (0..<channelCount).map { channel in
            Array(stride(from: channel, to: mixed.count - mixed.count % channelCount, by: channelCount).map { mixed[$0] })
        }
    }
}
