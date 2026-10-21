import Testing
import CastDomain
import TestSupport

private let feature = "sender/keyframe_requests"

private func rows(_ outline: String) throws -> [ExampleRow] {
    try ExamplesTable.load(feature: feature, outline: outline)
}

/// A scheduler whose last IDR came out at `idrAtMs`, with nothing pending.
private func afterIDR(atMs idrAtMs: Int64, holdOffMs: Int64 = KeyframeScheduler.defaultHoldOffMs) -> KeyframeScheduler {
    var scheduler = KeyframeScheduler(holdOffMs: holdOffMs)
    scheduler.encoded(isKeyframe: true, atMs: idrAtMs)
    return scheduler
}

private func ms(_ row: ExampleRow, _ field: String) throws -> Int64 {
    Int64(try row.int(field))
}

/// Sends one request and checks the spec's outcome: forced at once, or forced only once the
/// hold-off ended at `forcedAtMs`.
private func expectRequest(_ scheduler: inout KeyframeScheduler, _ row: ExampleRow) throws {
    let requestAtMs = try ms(row, "requestAtMs")
    let forcedAtMs = try ms(row, "forcedAtMs")

    let outcome = scheduler.request(atMs: requestAtMs)

    switch try row.string("outcome") {
    case "now":
        #expect(outcome == .now)
        #expect(scheduler.forcesNextFrame)
    default:
        #expect(outcome == .deferred(untilMs: forcedAtMs))
        #expect(scheduler.forcesNextFrame == false)
        scheduler.holdOffEnded()
        #expect(scheduler.forcesNextFrame)
    }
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

    @Test func theDefaultHoldOffIs600Ms() {
        #expect(KeyframeScheduler.defaultHoldOffMs == 600)
    }

    @Test(arguments: try rows("the 600 ms boundary decides between deferring and forcing at once"))
    func aRequestInsideTheHoldOffIsDeferredToItsEnd(row: ExampleRow) throws {
        var scheduler = afterIDR(atMs: try ms(row, "idrAtMs"))

        try expectRequest(&scheduler, row)
    }

    @Test(arguments: try rows("a P-frame does not restart the hold-off, a periodic IDR does"))
    func onlyAnIDRRestartsTheHoldOff(row: ExampleRow) throws {
        var scheduler = afterIDR(atMs: 0)
        scheduler.encoded(isKeyframe: try row.string("frameKind") == "IDR", atMs: try ms(row, "frameAtMs"))

        try expectRequest(&scheduler, row)
    }

    @Test(arguments: try rows("several requests inside the hold-off force exactly one IDR at its end"))
    func requestsInsideTheHoldOffCollapseIntoOne(row: ExampleRow) throws {
        var scheduler = afterIDR(atMs: 0)

        let outcomes = try row.intList("requestsAtMs").map { scheduler.request(atMs: Int64($0)) }
        scheduler.holdOffEnded()
        let forcedAtEnd = scheduler.forcesNextFrame
        scheduler.encoded(isKeyframe: true, atMs: try ms(row, "forcedAtMs"))
        scheduler.holdOffEnded()

        #expect(outcomes.filter { $0 != .alreadyDeferred }.count == (try row.int("forcedIDRs")))
        #expect(outcomes.first == .deferred(untilMs: try ms(row, "forcedAtMs")))
        #expect(outcomes.dropFirst().allSatisfy { $0 == .alreadyDeferred })
        #expect(forcedAtEnd)
        #expect(scheduler.forcesNextFrame == false)
    }

    /// The end of a hold-off with nothing deferred forces nothing.
    @Test func aHoldOffEndWithoutADeferredRequestForcesNothing() {
        var scheduler = afterIDR(atMs: 0)

        scheduler.holdOffEnded()

        #expect(scheduler.forcesNextFrame == false)
    }

    @Test(arguments: [(Int64(249), KeyframeRequestOutcome.deferred(untilMs: 250)), (250, .now)])
    func theHoldOffIsConfigurable(requestAtMs: Int64, outcome: KeyframeRequestOutcome) {
        var scheduler = afterIDR(atMs: 0, holdOffMs: 250)

        #expect(scheduler.request(atMs: requestAtMs) == outcome)
    }

    /// The encoder may drop a frame or emit a P-frame that was submitted before the request;
    /// the request stands until an IDR actually comes out.
    @Test func aForcedRequestStandsUntilAKeyframeComesOut() {
        var scheduler = afterIDR(atMs: 0)
        _ = scheduler.request(atMs: 1_000)

        scheduler.encoded(isKeyframe: false, atMs: 1_016)
        let afterPFrame = scheduler.forcesNextFrame
        scheduler.encoded(isKeyframe: true, atMs: 1_033)

        #expect(afterPFrame)
        #expect(scheduler.forcesNextFrame == false)
    }

    /// While a keyframe is already due (the first frame, or a dropped forced one), a request is
    /// answered at once, so the latest frame is offered again.
    @Test func aRequestWhileAKeyframeIsDueIsAnsweredAtOnce() {
        var scheduler = KeyframeScheduler()

        #expect(scheduler.request(atMs: 0) == .now)
        #expect(scheduler.forcesNextFrame)
    }

    @Test func aPFrameAloneDoesNotForceTheNext() {
        var scheduler = afterIDR(atMs: 0)

        scheduler.encoded(isKeyframe: false, atMs: 16)

        #expect(scheduler.forcesNextFrame == false)
    }
}
