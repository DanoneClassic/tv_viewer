import CastDomain
import Foundation
import Testing
import TestSupport

private func notices(of stream: AudioMirroringStream) async -> [StreamNotice] {
    var collected: [StreamNotice] = []
    for await notice in stream.notices { collected.append(notice) }
    return collected
}

/// The sound is a companion, so its failure is not the stream's: the stream announces it instead.
@Suite(.timeLimit(.minutes(1)))
struct AudioMirroringStreamNoticeTests {
    private func running() async -> (video: FakeMirroringStream, audio: FakeAudioStream, stream: AudioMirroringStream, task: Task<Void, Error>) {
        let video = FakeMirroringStream()
        let audio = FakeAudioStream()
        let stream = AudioMirroringStream(video: video, audio: audio)
        let task = Task { try await stream.run() }
        _ = await video.nextAction()
        await audio.started()
        return (video, audio, stream, task)
    }

    @Test func aFailingAudioCaptureIsAnnouncedWhileTheVideoKeepsRunning() async {
        let rig = await running()

        rig.audio.fail(FakeMirroringError("audio device gone"))
        var iterator = rig.stream.notices.makeAsyncIterator()

        #expect(await iterator.next() == .audioFailed)
        await rig.stream.forceKeyframe()
        #expect(await rig.video.nextAction() == .keyframeForced)
        rig.task.cancel()
    }

    @Test func aVideoFailureStopsTheAudioWithoutAnAudioNotice() async {
        let rig = await running()

        rig.video.fail(FakeMirroringError("encoder"))
        _ = try? await rig.task.value

        #expect(await notices(of: rig.stream) == [])
    }

    @Test func cancellingTheStreamIsNoAudioFailure() async {
        let rig = await running()

        rig.task.cancel()
        _ = try? await rig.task.value

        #expect(await notices(of: rig.stream) == [])
    }

    @Test func aStreamWithoutAudioNeverAnnouncesAnything() async {
        var iterator = SilentStream().notices.makeAsyncIterator()

        #expect(await iterator.next() == nil)
    }
}

/// A stream that keeps the default `notices`, as `MirroringPipeline` does.
private struct SilentStream: MirroringStream {
    func run() async throws {}
    func forceKeyframe() async {}
    func setBitrate(_ bitrate: Int) async throws {}
}
