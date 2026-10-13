import Testing
import CastDomain

@Suite
struct KeyframeSchedulerTests {
    /// The receiver cannot decode anything before the first IDR.
    @Test func theFirstFrameIsForced() {
        let scheduler = KeyframeScheduler()

        #expect(scheduler.forcesNextFrame)
    }

    @Test func aKeyframeOutputEndsTheForcing() {
        var scheduler = KeyframeScheduler()

        scheduler.encoded(isKeyframe: true)

        #expect(scheduler.forcesNextFrame == false)
    }

    /// docs/protocol.md §5.4: after KEYFRAME_REQUEST the next encoded frame is an IDR.
    @Test func aRequestForcesTheNextFrame() {
        var scheduler = KeyframeScheduler()
        scheduler.encoded(isKeyframe: true)

        scheduler.request()

        #expect(scheduler.forcesNextFrame)
    }

    /// The encoder may drop a frame or emit a P-frame that was submitted before the request;
    /// the request stands until an IDR actually comes out.
    @Test func aRequestStandsUntilAKeyframeComesOut() {
        var scheduler = KeyframeScheduler()
        scheduler.encoded(isKeyframe: true)
        scheduler.request()

        scheduler.encoded(isKeyframe: false)
        let afterPFrame = scheduler.forcesNextFrame
        scheduler.encoded(isKeyframe: true)

        #expect(afterPFrame)
        #expect(scheduler.forcesNextFrame == false)
    }

    @Test func aPFrameAloneDoesNotForceTheNext() {
        var scheduler = KeyframeScheduler()
        scheduler.encoded(isKeyframe: true)

        scheduler.encoded(isKeyframe: false)

        #expect(scheduler.forcesNextFrame == false)
    }
}
