import Testing
import CastProtocol
import TestSupport

@Suite
struct SendScheduleTests {
    /// A frame of up to 64 datagrams leaves in one burst; a larger one (an IDR) in chunks of 64,
    /// so it does not overrun the access point's queue at once.
    @Test(arguments: try GoldenVectors.load("send_schedule"))
    func splitsAFramesDatagramsIntoChunksOfAtMost64(golden: GoldenCase) throws {
        let chunks = SendSchedule.chunks(count: try golden.input.int("datagramCount"))
        let sizes = try golden.expected.array("chunkSizes").map { try $0.int() }

        #expect(chunks.map(\.count) == sizes)
        #expect(chunks.first?.lowerBound ?? 0 == 0)
        #expect(zip(chunks, chunks.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
        #expect(SendSchedule.maxDatagramsPerChunk == (try golden.expected.int("maxDatagramsPerChunk")))
    }

    /// About 1 ms between chunks: a 400-datagram IDR leaves over ~6 ms.
    @Test(arguments: try GoldenVectors.load("send_schedule").prefix(1))
    func chunksArePacedOneMillisecondApart(golden: GoldenCase) throws {
        let pauseMs = try golden.expected.int("pauseBetweenChunksMs")

        #expect(SendSchedule.pauseBetweenChunks == .milliseconds(pauseMs))
    }
}
