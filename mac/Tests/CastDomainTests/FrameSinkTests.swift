import Testing
import CastDomain

private struct CaptureBroke: Error, Equatable {}

private func frame(_ id: Int) -> CapturedFrame<Int> {
    CapturedFrame(image: id, presentationTimeUs: Int64(id) * 16_666)
}

/// Reads up to `count` frames, or fewer if the stream ends.
private func read(_ count: Int, from sink: FrameSink<Int>) async throws -> [Int] {
    var iterator = sink.frames.makeAsyncIterator()
    var images: [Int] = []
    while images.count < count, let next = try await iterator.next() {
        images.append(next.image)
    }
    return images
}

@Suite
struct FrameSinkTests {
    @Test func aDeliveredFrameReachesTheReader() async throws {
        let sink = FrameSink<Int>()

        sink.deliver(frame(1))
        sink.finish()

        #expect(try await read(5, from: sink) == [1])
    }

    /// Back-pressure (T4.3): a frame that waits is replaced by a newer one, never queued behind it.
    @Test(arguments: [2, 3, 10])
    func whileTheReaderIsBusyOnlyTheNewestFrameWaits(delivered: Int) async throws {
        let sink = FrameSink<Int>()

        for id in 1...delivered { sink.deliver(frame(id)) }
        sink.finish()

        #expect(try await read(5, from: sink) == [delivered])
        #expect(sink.droppedFrames == delivered - 1)
    }

    @Test func framesTakenInTimeAreNotDropped() async throws {
        let sink = FrameSink<Int>()
        var iterator = sink.frames.makeAsyncIterator()

        sink.deliver(frame(1))
        let first = try await iterator.next()
        sink.deliver(frame(2))
        let second = try await iterator.next()

        #expect([first?.image, second?.image] == [1, 2])
        #expect(sink.droppedFrames == 0)
    }

    /// A static screen produces no new frames, yet a keyframe request needs one to encode.
    @Test func theLatestFrameCanBeDeliveredAgainAfterItWasTaken() async throws {
        let sink = FrameSink<Int>()
        var iterator = sink.frames.makeAsyncIterator()
        sink.deliver(frame(1))
        sink.deliver(frame(2))
        _ = try await iterator.next()

        sink.redeliverLatest()
        let again = try await iterator.next()

        #expect(again == frame(2))
    }

    @Test func nothingIsRedeliveredBeforeTheFirstFrame() async throws {
        let sink = FrameSink<Int>()

        sink.redeliverLatest()
        sink.finish()

        #expect(try await read(5, from: sink).isEmpty)
    }

    @Test func aCaptureFailureEndsTheFramesWithItsError() async throws {
        let sink = FrameSink<Int>()

        sink.deliver(frame(1))
        sink.fail(CaptureBroke())

        await #expect(throws: CaptureBroke.self) { try await read(5, from: sink) }
    }

    @Test func framesAfterTheEndAreIgnored() async throws {
        let sink = FrameSink<Int>()

        sink.finish()
        sink.deliver(frame(1))

        #expect(try await read(5, from: sink).isEmpty)
    }
}

@Suite
struct CaptureFrameStatusTests {
    @Test(arguments: CaptureFrameStatus.allCases)
    func onlyACompleteFrameCarriesANewImage(status: CaptureFrameStatus) {
        #expect(status.carriesNewImage == (status == .complete))
    }
}
