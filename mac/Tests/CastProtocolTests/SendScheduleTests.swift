import Testing
import CastProtocol

@Suite
struct SendScheduleTests {
    /// A frame of up to 64 datagrams leaves in one burst; a larger one (an IDR) in chunks of 64,
    /// so it does not overrun the access point's queue at once.
    @Test(arguments: [
        (0, [Range<Int>]()),
        (1, [0..<1]),
        (64, [0..<64]),
        (65, [0..<64, 64..<65]),
        (128, [0..<64, 64..<128]),
        (129, [0..<64, 64..<128, 128..<129]),
        (400, [0..<64, 64..<128, 128..<192, 192..<256, 256..<320, 320..<384, 384..<400]),
    ])
    func splitsAFramesDatagramsIntoChunksOfAtMost64(count: Int, chunks: [Range<Int>]) {
        #expect(SendSchedule.chunks(count: count) == chunks)
    }

    /// About 1 ms between chunks: a 400-datagram IDR leaves over ~6 ms.
    @Test func chunksArePacedOneMillisecondApart() {
        #expect(SendSchedule.pauseBetweenChunks == .milliseconds(1))
    }
}
