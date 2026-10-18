import Testing
import CastDomain

/// A scheduler whose last IDR came out at `idrAtMs`, with nothing pending.
private func afterIDR(atMs idrAtMs: Int64, holdOffMs: Int64 = KeyframeScheduler.defaultHoldOffMs) -> KeyframeScheduler {
    var scheduler = KeyframeScheduler(holdOffMs: holdOffMs)
    scheduler.encoded(isKeyframe: true, atMs: idrAtMs)
    return scheduler
}

@Suite
struct KeyframeSchedulerTests {
    /// The receiver cannot decode anything before the first IDR.
    @Test func theFirstFrameIsForced() {
        let scheduler = KeyframeScheduler()

        #expect(scheduler.forcesNextFrame)
    }

    @Test func aKeyframeOutputEndsTheForcing() {
        let scheduler = afterIDR(atMs: 0)

        #expect(scheduler.forcesNextFrame == false)
    }

    /// docs/protocol.md §5.4: an IDR takes longer than one frame to reach a slow TV and decode;
    /// a request sent before the TV could judge it would only feed a keyframe storm. The TV's own
    /// 250 ms limit makes it ask again if that IDR really was lost.
    @Test(arguments: [
        (Int64(1_000), false), (1_001, false), (1_599, false), (1_600, true), (1_601, true), (60_000, true),
    ])
    func aRequestWithinTheHoldOffAfterAnIDRIsIgnored(requestAtMs: Int64, forced: Bool) {
        var scheduler = afterIDR(atMs: 1_000)

        scheduler.request(atMs: requestAtMs)

        #expect(scheduler.forcesNextFrame == forced)
    }

    @Test func theDefaultHoldOffIs600Ms() {
        #expect(KeyframeScheduler.defaultHoldOffMs == 600)
    }

    @Test(arguments: [(Int64(249), false), (250, true)])
    func theHoldOffIsConfigurable(requestAtMs: Int64, forced: Bool) {
        var scheduler = afterIDR(atMs: 0, holdOffMs: 250)

        scheduler.request(atMs: requestAtMs)

        #expect(scheduler.forcesNextFrame == forced)
    }

    /// The encoder's periodic IDR is an IDR like any other: the TV needs time to receive it too.
    @Test func aPeriodicIDRRestartsTheHoldOff() {
        var scheduler = afterIDR(atMs: 0)
        scheduler.encoded(isKeyframe: true, atMs: 10_000)

        scheduler.request(atMs: 10_300)

        #expect(scheduler.forcesNextFrame == false)
    }

    @Test func pFramesDoNotRestartTheHoldOff() {
        var scheduler = afterIDR(atMs: 0)
        scheduler.encoded(isKeyframe: false, atMs: 500)

        scheduler.request(atMs: 700)

        #expect(scheduler.forcesNextFrame)
    }

    /// The encoder may drop a frame or emit a P-frame that was submitted before the request;
    /// the request stands until an IDR actually comes out.
    @Test func anAcceptedRequestStandsUntilAKeyframeComesOut() {
        var scheduler = afterIDR(atMs: 0)
        scheduler.request(atMs: 1_000)

        scheduler.encoded(isKeyframe: false, atMs: 1_016)
        let afterPFrame = scheduler.forcesNextFrame
        scheduler.encoded(isKeyframe: true, atMs: 1_033)

        #expect(afterPFrame)
        #expect(scheduler.forcesNextFrame == false)
    }

    /// Before the first IDR came out the first frame is still forced, whatever the requests.
    @Test func aRequestBeforeTheFirstIDRKeepsTheFirstFrameForced() {
        var scheduler = KeyframeScheduler()

        scheduler.request(atMs: 0)

        #expect(scheduler.forcesNextFrame)
    }

    @Test func aPFrameAloneDoesNotForceTheNext() {
        var scheduler = afterIDR(atMs: 0)

        scheduler.encoded(isKeyframe: false, atMs: 16)

        #expect(scheduler.forcesNextFrame == false)
    }
}
