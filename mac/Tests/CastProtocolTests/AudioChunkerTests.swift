import Foundation
import Testing
@testable import CastProtocol

private let bytesPerFrame = 4

/// `count` stereo frames numbered from `first`; frame n is the bytes [n low, n high, 0, 0], so a
/// chunk shows which frames it carries.
private func frames(_ first: Int, _ count: Int) -> Data {
    Data((first..<first + count).flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8), 0, 0] })
}

private func silence(_ count: Int) -> Data {
    Data(repeating: 0, count: count * bytesPerFrame)
}

private func starts(_ chunks: [AudioChunker.Chunk]) -> [Int64] {
    chunks.map(\.startFrame)
}

/// docs/protocol.md §3.3: 5 ms packets of exactly 240 frames whose timestamp is the index of their
/// first sample. Capture buffers come in any size, so the chunker re-blocks them.
@Suite struct AudioChunkerTests {
    @Test func aBufferOfExactlyOneChunkComesOutWhole() {
        var chunker = AudioChunker(channels: 2)

        let chunks = chunker.append(frames(0, 240), startFrame: 0)

        #expect(chunks == [AudioChunker.Chunk(startFrame: 0, payload: frames(0, 240))])
    }

    @Test func aLargeBufferIsCutIntoChunksWithRunningIndexes() {
        var chunker = AudioChunker(channels: 2)

        let chunks = chunker.append(frames(0, 600), startFrame: 0)

        #expect(starts(chunks) == [0, 240])
        #expect(chunks.map(\.payload) == [frames(0, 240), frames(240, 240)])
    }

    @Test func aShortBufferWaitsForTheNextOne() {
        var chunker = AudioChunker(channels: 2)

        #expect(chunker.append(frames(0, 100), startFrame: 0).isEmpty)
        let chunks = chunker.append(frames(100, 200), startFrame: 100)

        #expect(chunks == [AudioChunker.Chunk(startFrame: 0, payload: frames(0, 240))])
    }

    @Test func leftoversAreCarriedAcrossManyBuffersWithoutDrift() {
        var chunker = AudioChunker(channels: 2)
        var emitted: [AudioChunker.Chunk] = []
        var next = 0
        for size in [441, 17, 480, 1, 959, 240, 3] {
            emitted += chunker.append(frames(next, size), startFrame: Int64(next))
            next += size
        }

        // 2141 frames in: eight whole chunks, 221 frames still waiting.
        #expect(starts(emitted) == (0..<8).map { Int64($0 * 240) })
        #expect(emitted.map(\.payload) == (0..<8).map { frames($0 * 240, 240) })
    }

    @Test func theFirstBufferDefinesTheStartIndex() {
        var chunker = AudioChunker(channels: 2)

        let chunks = chunker.append(frames(0, 240), startFrame: 96_000)

        #expect(starts(chunks) == [96_000])
    }

    @Test func monoUsesTwoBytesPerFrame() {
        var chunker = AudioChunker(channels: 1)

        let chunks = chunker.append(Data(repeating: 7, count: 480), startFrame: 0)

        #expect(chunks.count == 1)
        #expect(chunks[0].payload.count == 480)
    }

    // MARK: discontinuities (a capture that dropped or repeated audio)

    /// A start within 10 ms of where the running count expects it is timing noise: the count rules.
    @Test(arguments: [-479, -1, 0, 1, 479] as [Int64])
    func startsWithinTenMillisecondsOfTheExpectedOneAreContiguous(offset: Int64) {
        var chunker = AudioChunker(channels: 2)
        _ = chunker.append(frames(0, 240), startFrame: 0)

        let chunks = chunker.append(frames(240, 240), startFrame: 240 + offset)

        #expect(chunks == [AudioChunker.Chunk(startFrame: 240, payload: frames(240, 240))])
    }

    /// A hole of 10 ms or more is filled with silence, so later audio keeps its place in time.
    @Test(arguments: [480, 960, 4800] as [Int64])
    func aHoleIsFilledWithSilence(hole: Int64) {
        var chunker = AudioChunker(channels: 2)
        _ = chunker.append(frames(0, 240), startFrame: 0)

        let chunks = chunker.append(frames(1000, 240), startFrame: 240 + hole)

        let expected: Data = silence(Int(hole)) + frames(1000, 240)
        let chunkCount = Int(hole) / 240 + 1
        let expectedStarts: [Int64] = (0..<chunkCount).map { Int64(240 + $0 * 240) }
        let joined: Data = chunks.reduce(Data()) { $0 + $1.payload }
        #expect(starts(chunks) == expectedStarts)
        #expect(joined == expected)
    }

    /// Longer than 100 ms is a restart rather than a glitch: no silence is sent, the index jumps
    /// and the half-built chunk is dropped.
    @Test func aHoleBeyondOneHundredMillisecondsRestartsAtTheNewIndex() {
        var chunker = AudioChunker(channels: 2)
        _ = chunker.append(frames(0, 300), startFrame: 0)

        let chunks = chunker.append(frames(500, 240), startFrame: 300 + 4801)

        #expect(chunks == [AudioChunker.Chunk(startFrame: 5101, payload: frames(500, 240))])
    }

    /// Audio that overlaps what was already counted (a repeated buffer) is cut off at the front.
    @Test func anOverlapIsTrimmedFromTheFront() {
        var chunker = AudioChunker(channels: 2)
        _ = chunker.append(frames(0, 240), startFrame: 0)

        let chunks = chunker.append(frames(0, 720), startFrame: 240 - 480)

        #expect(chunks == [AudioChunker.Chunk(startFrame: 240, payload: frames(480, 240))])
    }

    @Test func aBufferEntirelyInThePastIsDropped() {
        var chunker = AudioChunker(channels: 2)
        _ = chunker.append(frames(0, 480), startFrame: 0)

        #expect(chunker.append(frames(0, 240), startFrame: 0).isEmpty)
        let chunks = chunker.append(frames(480, 240), startFrame: 480)

        #expect(starts(chunks) == [480])
    }

    @Test func aJumpBackBeyondOneHundredMillisecondsRestartsAtTheNewIndex() {
        var chunker = AudioChunker(channels: 2)
        _ = chunker.append(frames(0, 6000), startFrame: 100_000)

        let chunks = chunker.append(frames(0, 240), startFrame: 100_000 + 6000 - 4801)

        #expect(chunks == [AudioChunker.Chunk(startFrame: 101_199, payload: frames(0, 240))])
    }

    @Test func aTrailingPartialFrameIsIgnored() {
        var chunker = AudioChunker(channels: 2)

        let chunks = chunker.append(frames(0, 240) + Data([9, 9]), startFrame: 0)

        #expect(chunks == [AudioChunker.Chunk(startFrame: 0, payload: frames(0, 240))])
    }
}
