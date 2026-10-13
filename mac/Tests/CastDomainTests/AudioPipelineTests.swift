import CastDomain
import Foundation
import Testing
import TestSupport

private let capture = AudioCaptureConfiguration(for: AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2))

/// An audio pipeline over fakes, plus its running `run()` task.
private struct Rig {
    let source: FakeAudioSource
    let sender = FakeMediaSender()
    let pipeline: AudioPipeline

    init(source: FakeAudioSource = FakeAudioSource(), packetizer: FakeAudioPacketizer = FakeAudioPacketizer()) {
        self.source = source
        pipeline = AudioPipeline(source: source, packetizer: packetizer, sender: sender, capture: capture)
    }

    /// Runs the pipeline and returns once capture has been started.
    func run() async -> Task<Void, Error> {
        let task = Task { [pipeline] in try await pipeline.run() }
        await source.started()
        return task
    }
}

private func failure(of task: Task<Void, Error>) async -> Error? {
    do {
        try await task.value
        return nil
    } catch {
        return error
    }
}

@Suite(.timeLimit(.minutes(1)))
struct AudioPipelineTests {
    @Test func capturesWithTheConfigurationItWasGiven() async {
        let rig = Rig()
        let task = await rig.run()

        #expect(rig.source.configuration == capture)
        task.cancel()
    }

    @Test func aCapturedBufferIsPacketizedAndSent() async {
        let rig = Rig()
        let task = await rig.run()

        rig.source.deliver(frames: 480, atUs: 7)

        #expect(await rig.sender.nextBatch() == [Data([7])])
        task.cancel()
    }

    @Test func buffersAreSentInTheOrderTheyWereCaptured() async {
        let rig = Rig()
        let task = await rig.run()

        for time in 1...3 { rig.source.deliver(frames: 240, atUs: Int64(time)) }

        #expect(await rig.sender.nextBatch() == [Data([1])])
        #expect(await rig.sender.nextBatch() == [Data([2])])
        #expect(await rig.sender.nextBatch() == [Data([3])])
        task.cancel()
    }

    /// While the packetizer gathers a 5 ms packet it has nothing to send: no empty batch goes out.
    @Test func aBufferThatCompletesNoPacketSendsNothing() async {
        let rig = Rig()
        let task = await rig.run()

        rig.source.deliver(frames: 100, atUs: 1)
        rig.source.deliver(frames: 240, atUs: 2)

        #expect(await rig.sender.nextBatch() == [Data([2])])
        task.cancel()
    }

    @Test func aCaptureFailureEndsTheRunWithItsError() async {
        let rig = Rig()
        let task = await rig.run()

        rig.source.fail(FakeMirroringError("audio device gone"))

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("audio device gone"))
    }

    @Test func aCaptureThatEndsByItselfEndsTheRun() async {
        let rig = Rig()
        let task = await rig.run()

        rig.source.end()

        #expect(await failure(of: task) as? MirroringError == .captureEnded)
    }

    @Test func aCaptureThatCannotStartEndsTheRun() async {
        let rig = Rig(source: FakeAudioSource(failingStartWith: FakeMirroringError("no permission")))

        let task = await rig.run()

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("no permission"))
    }

    @Test func aPacketizerFailureEndsTheRun() async {
        let rig = Rig(packetizer: FakeAudioPacketizer(failingWith: FakeMirroringError("bad buffer")))
        let task = await rig.run()

        rig.source.deliver(frames: 240, atUs: 1)

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("bad buffer"))
    }

    @Test func aSendFailureEndsTheRun() async {
        let rig = Rig()
        let task = await rig.run()
        rig.sender.failSending(with: FakeMirroringError("network"))

        rig.source.deliver(frames: 240, atUs: 1)

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("network"))
    }

    /// However the run ends, capture stops. The sender is shared with the video stream, which
    /// owns it: audio never closes it.
    @Test(arguments: AudioEnding.allCases)
    func everyEndingStopsCaptureAndLeavesTheSenderOpen(ending: AudioEnding) async {
        let rig = Rig(source: FakeAudioSource(failingStartWith: ending == .startFailed ? FakeMirroringError("start") : nil))
        let task = await rig.run()

        ending.trigger(rig.source, task)
        _ = await failure(of: task)

        #expect(rig.source.stopCount == 1)
        #expect(rig.sender.closeCount == 0)
    }
}

enum AudioEnding: Sendable, CaseIterable {
    case cancelled, captureFailed, captureEnded, startFailed

    func trigger(_ source: FakeAudioSource, _ task: Task<Void, Error>) {
        switch self {
        case .cancelled: task.cancel()
        case .captureFailed: source.fail(FakeMirroringError("capture"))
        case .captureEnded: source.end()
        case .startFailed: break
        }
    }
}
