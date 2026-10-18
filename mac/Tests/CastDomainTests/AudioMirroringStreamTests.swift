import CastDomain
import Foundation
import Testing
import TestSupport

private let capture = CaptureConfiguration(
    for: StreamConfig(
        codec: "h264", resolution: Resolution(width: 1920, height: 1080), fps: 60,
        bitrate: 12_000_000, maxBitrate: 12_000_000))

private func failure(of task: Task<Void, Error>) async -> Error? {
    do {
        try await task.value
        return nil
    } catch {
        return error
    }
}

private struct Rig {
    let video = FakeMirroringStream()
    let audio = FakeAudioStream()
    let stream: AudioMirroringStream

    init() {
        stream = AudioMirroringStream(video: video, audio: audio)
    }

    /// Runs the stream and returns once both halves run.
    func run() async -> Task<Void, Error> {
        let task = Task { [stream] in try await stream.run() }
        _ = await video.nextAction()
        await audio.started()
        return task
    }
}

/// Screen and sound as one `MirroringStream`: the screen decides how long the stream lives, the
/// sound is a companion that must not take the screen down (and the other way round it stops with it).
@Suite(.timeLimit(.minutes(1)))
struct AudioMirroringStreamTests {
    @Test func keyframeRequestsAndBitrateChangesGoToTheVideo() async throws {
        let rig = Rig()
        let task = await rig.run()

        await rig.stream.forceKeyframe()
        try await rig.stream.setBitrate(8_000_000)

        #expect(await rig.video.nextAction() == .keyframeForced)
        #expect(await rig.video.nextAction() == .bitrateSet(8_000_000))
        task.cancel()
    }

    @Test func aVideoFailureEndsTheStreamAndStopsTheAudio() async {
        let rig = Rig()
        let task = await rig.run()

        rig.video.fail(FakeMirroringError("encoder"))

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("encoder"))
        #expect(rig.audio.cancelCount == 1)
    }

    /// No sound is better than no picture: the screen keeps going when the audio capture fails.
    @Test func anAudioFailureLeavesTheVideoRunning() async {
        let rig = Rig()
        let task = await rig.run()

        rig.audio.fail(FakeMirroringError("audio device gone"))
        await rig.stream.forceKeyframe()

        #expect(await rig.video.nextAction() == .keyframeForced)
        rig.video.fail(FakeMirroringError("later"))
        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("later"))
    }

    @Test func cancellingTheStreamCancelsBothHalves() async {
        let rig = Rig()
        let task = await rig.run()

        task.cancel()
        _ = await failure(of: task)

        #expect(await rig.video.nextAction() == .cancelled)
        #expect(rig.audio.cancelCount == 1)
    }

    /// The point of T5.1's separate path: while the encoder is stuck on a frame, sound still goes out.
    @Test func soundIsSentWhileTheEncoderIsBusy() async {
        let source = FakeScreenSource()
        let encoder = FakeVideoEncoder()
        let audioSource = FakeAudioSource()
        let sender = FakeMediaSender()
        let stream = AudioMirroringStream(
            video: MirroringPipeline<Int>(
                source: source, encoder: encoder, packetizer: FakeVideoPacketizer(), sender: sender,
                capture: capture, bitrate: 12_000_000, clock: FakeSleepingClock()),
            audio: AudioPipeline(
                source: audioSource, packetizer: FakeAudioPacketizer(), sender: sender,
                capture: AudioCaptureConfiguration(for: AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2))))
        let task = Task { try await stream.run() }
        await source.started()
        await audioSource.started()
        encoder.holdNextFrame()
        source.deliver(1, atUs: 1_000)
        _ = await encoder.nextCall()

        audioSource.deliver(frames: 240, atUs: 9)

        #expect(await sender.nextBatch() == [Data([9])])
        encoder.release()
        #expect(await sender.nextBatch() == [Data([1])])
        task.cancel()
    }
}
