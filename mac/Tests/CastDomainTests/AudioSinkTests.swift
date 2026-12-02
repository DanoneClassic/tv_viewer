import CastDomain
import Foundation
import Testing

private func audio(_ time: Int64) -> CapturedAudio {
    CapturedAudio(channels: [[0], [0]], presentationTimeUs: time)
}

private func drain(_ sink: AudioSink) async throws -> [Int64] {
    var times: [Int64] = []
    for try await buffer in sink.buffers { times.append(buffer.presentationTimeUs) }
    return times
}

/// Back-pressure of the audio path: capture never waits for the sender. When the sender stalls,
/// the oldest audio is dropped (stale audio is worse than a short hole, the chunker fills it).
@Suite(.timeLimit(.minutes(1)))
struct AudioSinkTests {
    @Test func buffersComeOutInOrder() async throws {
        let sink = AudioSink()

        for time in 1...3 { sink.deliver(audio(Int64(time))) }
        sink.finish()

        #expect(try await drain(sink) == [1, 2, 3])
    }

    @Test func aStalledConsumerKeepsOnlyTheNewestEightBuffers() async throws {
        let sink = AudioSink()

        for time in 1...20 { sink.deliver(audio(Int64(time))) }
        sink.finish()

        #expect(try await drain(sink) == Array(13...20))
    }

    @Test func aFailureEndsTheStreamWithItsError() async {
        let sink = AudioSink()
        sink.deliver(audio(1))
        sink.fail(FakeError())

        await #expect(throws: FakeError.self) { _ = try await drain(sink) }
    }
}

private struct FakeError: Error {}
