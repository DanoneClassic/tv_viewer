import CastDomain
import Testing

/// One report a second, from 1 s on; `late` and `decode` give each report's lateFrames and decodeMs.
private func reports(late: [Int] = [], decode: [Int] = [], received: Int = 100) -> [(Int64, ReceiverReport)] {
    let count = max(late.count, decode.count)
    return (0..<count).map { index in
        let report = ReceiverReport(
            received: received, lost: 0,
            lateFrames: index < late.count ? late[index] : 0,
            decodeMs: index < decode.count ? decode[index] : 8)
        return (Int64(index + 1) * 1_000, report)
    }
}

/// The positions of the reports at which `sut` asked for a lower pixel rate.
private func overloads(_ fed: [(Int64, ReceiverReport)], _ sut: OverloadDetector = OverloadDetector()) -> [Int] {
    var detector = sut
    return fed.indices.filter { detector.isOverloaded(after: fed[$0].1, atMs: fed[$0].0) }
}

/// docs/protocol.md §5.1 "Pixel-rate adaptation": a receiver that cannot keep up with the pixel
/// rate declines frames (lateFrames) or decodes ever slower (decodeMs); either asks for a lower rung.
@Suite struct OverloadDetectorTests {
    @Test(arguments: [
        ([1, 1, 0, 0, 0, 0], [Int]()),
        ([1, 1, 1], [2]),
        ([1, 0, 1, 0, 1], [4]),
        ([0, 3, 0, 5, 0, 0, 1], []),
        ([1, 0, 0, 0, 0, 1, 1], []),
        ([0, 0, 0, 0, 0, 0, 0], []),
    ])
    func lateFramesInThreeOfTheLastFiveReportsAreAnOverload(late: [Int], expected: [Int]) {
        #expect(overloads(reports(late: late)) == expected)
    }

    @Test(arguments: [
        ([10, 19, 19, 19, 19], [Int]()),
        ([10, 20, 20, 20], [3]),
        ([10, 20, 20, 10, 20, 20], []),
        ([10, 20, 20, 15, 20, 20, 20], [6]),
        ([20, 10, 20, 20, 20], [4]),
        ([10, 20, 20, 0, 20, 20], []),
        ([0, 10, 20, 20, 20], [4]),
    ])
    func decodingTwiceAsSlowAsTheStreamsBestForThreeReportsInARowIsAnOverload(decode: [Int], expected: [Int]) {
        #expect(overloads(reports(decode: decode)) == expected)
    }

    /// A report without received packets says nothing about the decoder's best.
    @Test func theBestDecodeTimeOnlyCountsReportsThatReceivedVideo() {
        var fed = reports(decode: [5], received: 0)
        fed += reports(decode: [10, 10, 10, 10]).map { ($0.0 + 1_000, $0.1) }

        #expect(overloads(fed) == [])
    }

    @Test(arguments: [(Int64(9_900), false), (10_000, true)])
    func noStepIsAskedForBeforeTheHoldOffEnds(at time: Int64, overloaded: Bool) {
        var sut = OverloadDetector(holdOffUntilMs: 10_000)
        let late = ReceiverReport(received: 100, lost: 0, lateFrames: 2)
        _ = sut.isOverloaded(after: late, atMs: time - 2_000)
        _ = sut.isOverloaded(after: late, atMs: time - 1_000)

        #expect(sut.isOverloaded(after: late, atMs: time) == overloaded)
    }

    @Test func anOverloadHoldsFurtherStepsOffForTenSeconds() {
        var sut = OverloadDetector()
        _ = overloadOnce(&sut, from: 1_000)

        #expect(sut.holdOffUntilMs == 13_000)
    }

    /// After a step the window starts empty: three fresh late reports are needed again.
    @Test func anOverloadStartsTheWindowAgain() {
        var sut = OverloadDetector()
        _ = overloadOnce(&sut, from: 1_000)
        let late = ReceiverReport(received: 100, lost: 0, lateFrames: 2)

        let answers = [13_000, 14_000, 15_000].map { sut.isOverloaded(after: late, atMs: Int64($0)) }

        #expect(answers == [false, false, true])
    }

    @Test func aSlowDecodeStreakStartsAgainAfterAnOverload() {
        var sut = OverloadDetector()
        let fed = reports(decode: [10, 20, 20, 20])
        #expect(fed.map { sut.isOverloaded(after: $0.1, atMs: $0.0) } == [false, false, false, true])

        let slow = ReceiverReport(received: 100, lost: 0, lateFrames: 0, decodeMs: 20)
        let answers = [14_000, 15_000, 16_000].map { sut.isOverloaded(after: slow, atMs: Int64($0)) }

        #expect(answers == [false, false, true])
    }

    private func overloadOnce(_ sut: inout OverloadDetector, from start: Int64) -> Bool {
        let late = ReceiverReport(received: 100, lost: 0, lateFrames: 2)
        return [start, start + 1_000, start + 2_000].map { sut.isOverloaded(after: late, atMs: $0) }.last ?? false
    }
}
