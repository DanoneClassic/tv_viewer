import Foundation
import Testing
import CastDomain
import TestSupport

private let capture = CaptureConfiguration(
    for: StreamConfig(
        codec: "h264", resolution: Resolution(width: 1920, height: 1080), fps: 60,
        bitrate: 12_000_000, maxBitrate: 12_000_000))

/// A pipeline over fakes, plus its running `run()` task.
private struct Rig {
    let source: FakeScreenSource
    let encoder = FakeVideoEncoder()
    let sender = FakeMediaSender()
    let clock = FakeSleepingClock()
    let pipeline: MirroringPipeline<Int>

    init(source: FakeScreenSource = FakeScreenSource(), packetizer: FakeVideoPacketizer = FakeVideoPacketizer()) {
        self.source = source
        pipeline = MirroringPipeline(
            source: source, encoder: encoder, packetizer: packetizer, sender: sender,
            capture: capture, bitrate: 12_000_000, clock: clock)
    }

    /// Runs the pipeline and returns once capture has been started.
    func run() async -> Task<Void, Error> {
        let task = Task { [pipeline] in try await pipeline.run() }
        await source.started()
        return task
    }

    /// Delivers one frame and waits until it was sent.
    func send(_ image: Int, atUs time: Int64) async -> [Data]? {
        source.deliver(image, atUs: time)
        return await sender.nextBatch()
    }
}

/// Polls until `clock` has `count` pending sleeps; false if it never does within a second.
private func waitForPendingSleeps(_ clock: FakeSleepingClock, toBe count: Int) async -> Bool {
    for _ in 0..<1_000 {
        if clock.pendingSleeps == count { return true }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(1))
    }
    return false
}

/// The error `task` ended with, or nil if it returned.
private func failure(of task: Task<Void, Error>) async -> Error? {
    do {
        try await task.value
        return nil
    } catch {
        return error
    }
}

@Suite(.timeLimit(.minutes(1)))
struct MirroringPipelineTests {
    @Test func capturesWithTheConfigurationItWasGiven() async {
        let rig = Rig()
        let task = await rig.run()

        #expect(rig.source.configuration == capture)
        task.cancel()
    }

    @Test func aCapturedFrameIsEncodedPacketizedAndSent() async {
        let rig = Rig()
        let task = await rig.run()

        let batch = await rig.send(7, atUs: 1_000)

        #expect(batch == [Data([7])])
        task.cancel()
    }

    @Test func theFirstFrameIsForcedToBeAKeyframeAndTheNextIsNot() async {
        let rig = Rig()
        let task = await rig.run()

        _ = await rig.send(1, atUs: 1_000)
        _ = await rig.send(2, atUs: 2_000)

        let first = await rig.encoder.nextCall()
        let second = await rig.encoder.nextCall()
        #expect([first?.forced, second?.forced] == [true, false])
        task.cancel()
    }

    /// A static screen captures nothing new, yet KEYFRAME_REQUEST needs a frame to encode: the
    /// latest one is encoded again, later than before.
    @Test func aKeyframeRequestEncodesTheLatestFrameAgainAsAKeyframe() async {
        let rig = Rig()
        let task = await rig.run()
        _ = await rig.send(1, atUs: 1_000)
        _ = await rig.send(2, atUs: 2_000)
        _ = await rig.encoder.nextCall()
        _ = await rig.encoder.nextCall()
        rig.clock.advance(byMs: KeyframeScheduler.defaultHoldOffMs)

        await rig.pipeline.forceKeyframe()
        let again = await rig.encoder.nextCall()

        #expect(again == FakeVideoEncoder.Call(image: 2, presentationTimeUs: 2_001, forced: true))
        #expect(await rig.sender.nextBatch() == [Data([2])])
        task.cancel()
    }

    /// docs/protocol.md §5.4: a request inside the hold-off is deferred; when the hold-off ends the
    /// latest captured frame is encoded as the IDR, even when the screen captured nothing new.
    @Test(arguments: try ExamplesTable.load(
        feature: "sender/keyframe_requests",
        outline: "at the end of the hold-off the latest captured frame is encoded as the IDR"))
    func aDeferredRequestEncodesTheLatestFrameAsAnIDRWhenTheHoldOffEnds(row: ExampleRow) async throws {
        let rig = Rig()
        let task = await rig.run()
        _ = await rig.send(1, atUs: 1_000)
        _ = await rig.encoder.nextCall()
        rig.clock.set(ms: 100)
        await rig.pipeline.forceKeyframe()

        var heldOff: [FakeVideoEncoder.Call?] = []
        for image in try row.intList("capturedDuringHoldOff") {
            _ = await rig.send(image, atUs: Int64(image) * 1_000)
            heldOff.append(await rig.encoder.nextCall())
        }
        rig.clock.set(ms: 600)
        let forced = await rig.encoder.nextCall()

        #expect(heldOff.allSatisfy { $0?.forced == false })
        #expect(forced?.image == (try row.int("forcedFrame")))
        #expect(forced?.forced == true)
        task.cancel()
    }

    /// Several requests inside one hold-off give exactly one forced IDR, at its end.
    @Test func requestsInsideTheHoldOffForceExactlyOneIDR() async {
        let rig = Rig()
        let task = await rig.run()
        _ = await rig.send(1, atUs: 1_000)
        _ = await rig.encoder.nextCall()
        rig.clock.set(ms: 100)
        await rig.pipeline.forceKeyframe()
        rig.clock.set(ms: 300)
        await rig.pipeline.forceKeyframe()

        rig.clock.set(ms: 600)
        let forced = await rig.encoder.nextCall()
        _ = await rig.sender.nextBatch()
        _ = await rig.send(2, atUs: 2_000)
        let next = await rig.encoder.nextCall()

        #expect(forced?.forced == true)
        #expect(next == FakeVideoEncoder.Call(image: 2, presentationTimeUs: 2_000, forced: false))
        task.cancel()
    }

    /// However the run ends, no hold-off timer is left behind.
    @Test func endingTheRunCancelsADeferredKeyframe() async {
        let rig = Rig()
        let task = await rig.run()
        _ = await rig.send(1, atUs: 1_000)
        rig.clock.set(ms: 100)
        await rig.pipeline.forceKeyframe()
        let pendingBefore = await waitForPendingSleeps(rig.clock, toBe: 1)

        task.cancel()
        _ = await failure(of: task)

        #expect(pendingBefore)
        #expect(await waitForPendingSleeps(rig.clock, toBe: 0))
    }

    /// The hold-off counts from when the IDR came out of the encoder, not from when it was asked for.
    @Test func theHoldOffCountsFromWhenTheIDRWasEncoded() async {
        let rig = Rig()
        let task = await rig.run()
        rig.encoder.holdNextFrame()
        rig.source.deliver(1, atUs: 1_000)
        _ = await rig.encoder.nextCall()
        rig.clock.advance(byMs: 1_000)
        rig.encoder.release()
        _ = await rig.sender.nextBatch()
        rig.clock.advance(byMs: KeyframeScheduler.defaultHoldOffMs - 1)

        await rig.pipeline.forceKeyframe()
        _ = await rig.send(2, atUs: 2_000)
        let next = await rig.encoder.nextCall()

        #expect(next?.forced == false)
        task.cancel()
    }

    /// Back-pressure (T4.3): frames captured while the encoder is busy are not queued; only the
    /// newest one is encoded next.
    @Test func framesCapturedWhileTheEncoderIsBusyCollapseToTheNewest() async {
        let rig = Rig()
        let task = await rig.run()
        rig.encoder.holdNextFrame()
        rig.source.deliver(1, atUs: 1_000)
        _ = await rig.encoder.nextCall()

        for image in 2...4 { rig.source.deliver(image, atUs: Int64(image) * 1_000) }
        rig.encoder.release()
        let next = await rig.encoder.nextCall()

        #expect(next?.image == 4)
        #expect(await rig.sender.nextBatch() == [Data([1])])
        #expect(await rig.sender.nextBatch() == [Data([4])])
        task.cancel()
    }

    /// The forced frame was dropped by the encoder, so the next one is forced again.
    @Test func aFrameTheEncoderDropsSendsNothingAndKeepsTheKeyframeDue() async {
        let rig = Rig()
        let task = await rig.run()
        rig.encoder.drop(image: 1)
        rig.source.deliver(1, atUs: 1_000)
        _ = await rig.encoder.nextCall()

        let batch = await rig.send(2, atUs: 2_000)
        let second = await rig.encoder.nextCall()

        #expect(batch == [Data([2])])
        #expect(second?.forced == true)
        task.cancel()
    }

    @Test func aBitrateChangeUpdatesTheRunningEncoder() async throws {
        let rig = Rig()

        try await rig.pipeline.setBitrate(8_000_000)
        try await rig.pipeline.setBitrate(9_600_000)

        #expect(rig.encoder.rates == [RateControl(bitrate: 8_000_000), RateControl(bitrate: 9_600_000)])
    }

    @Test func anUnchangedBitrateLeavesTheEncoderAlone() async throws {
        let rig = Rig()

        try await rig.pipeline.setBitrate(12_000_000)
        try await rig.pipeline.setBitrate(8_000_000)
        try await rig.pipeline.setBitrate(8_000_000)

        #expect(rig.encoder.rates == [RateControl(bitrate: 8_000_000)])
    }

    @Test func aCaptureFailureEndsTheRunWithItsError() async {
        let rig = Rig()
        let task = await rig.run()

        rig.source.fail(FakeMirroringError("display gone"))

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("display gone"))
    }

    @Test func aCaptureThatEndsByItselfEndsTheRun() async {
        let rig = Rig()
        let task = await rig.run()

        rig.source.end()

        #expect(await failure(of: task) as? MirroringError == .captureEnded)
    }

    @Test func aCaptureThatCannotStartEndsTheRun() async {
        let rig = Rig(source: FakeScreenSource(failingStartWith: FakeMirroringError("no permission")))

        let task = await rig.run()

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("no permission"))
    }

    @Test func anEncoderFailureEndsTheRun() async {
        let rig = Rig()
        let task = await rig.run()
        rig.encoder.failEncoding(with: FakeMirroringError("encoder"))

        rig.source.deliver(1, atUs: 1_000)

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("encoder"))
    }

    @Test func aPacketizerFailureEndsTheRun() async {
        let rig = Rig(packetizer: FakeVideoPacketizer(failingWith: FakeMirroringError("truncated")))
        let task = await rig.run()

        rig.source.deliver(1, atUs: 1_000)

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("truncated"))
    }

    @Test func aSendFailureEndsTheRun() async {
        let rig = Rig()
        let task = await rig.run()
        rig.sender.failSending(with: FakeMirroringError("network"))

        rig.source.deliver(1, atUs: 1_000)

        #expect(await failure(of: task) as? FakeMirroringError == FakeMirroringError("network"))
    }

    /// However the run ends, capture stops, the encoder is released and the sender closed.
    @Test(arguments: [
        PipelineEnding.cancelled, .captureFailed, .encoderFailed, .sendFailed, .startFailed,
    ])
    func everyEndingReleasesCaptureEncoderAndSender(ending: PipelineEnding) async {
        let rig = Rig(
            source: FakeScreenSource(failingStartWith: ending == .startFailed ? FakeMirroringError("start") : nil))
        let task = await rig.run()

        await ending.trigger(rig.source, rig.encoder, rig.sender, task)
        _ = await failure(of: task)

        #expect(rig.source.stopCount == 1)
        #expect(rig.encoder.invalidateCount == 1)
        #expect(rig.sender.closeCount == 1)
    }
}

enum PipelineEnding: Sendable, CaseIterable {
    case cancelled, captureFailed, encoderFailed, sendFailed, startFailed

    func trigger(_ source: FakeScreenSource, _ encoder: FakeVideoEncoder, _ sender: FakeMediaSender, _ task: Task<Void, Error>) async {
        switch self {
        case .cancelled: task.cancel()
        case .captureFailed: source.fail(FakeMirroringError("capture"))
        case .encoderFailed:
            encoder.failEncoding(with: FakeMirroringError("encoder"))
            source.deliver(1, atUs: 1_000)
        case .sendFailed:
            sender.failSending(with: FakeMirroringError("send"))
            source.deliver(1, atUs: 1_000)
        case .startFailed: break
        }
    }
}
