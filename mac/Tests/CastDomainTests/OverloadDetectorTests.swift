import CastDomain
import Testing
import TestSupport

private func rows(_ outline: String) -> [ExampleRow] {
    (try? ExamplesTable.load(feature: "sender/pixel_rate_adaptation", outline: outline)) ?? []
}

/// "1,0,1" -> [1, 0, 1]; "none" -> [].
private func ints(_ cell: String?) -> [Int] {
    guard let cell, cell != "none" else { return [] }
    return cell.split(separator: ",").compactMap { Int($0) }
}

/// The spec numbers reports from 1; the detector helper below returns 0-based positions.
private func positions(_ cell: String?) -> [Int] { ints(cell).map { $0 - 1 } }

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
    @Test(arguments: rows("late frames in the last five reports decide the overload"))
    func lateFramesInThreeOfTheLastFiveReportsAreAnOverload(row: ExampleRow) {
        #expect(overloads(reports(late: ints(row["lateFrames"]))) == positions(row["overloadedAfter"]))
    }

    @Test(arguments: rows("a streak of slow decodes decides the overload"))
    func decodingTwiceAsSlowAsTheStreamsBestForThreeReportsInARowIsAnOverload(row: ExampleRow) {
        #expect(overloads(reports(decode: ints(row["decodeMs"]))) == positions(row["overloadedAfter"]))
    }

    /// A report without received packets says nothing about the decoder's best.
    @Test(arguments: rows("the best decodeMs counts only reports that received video"))
    func theBestDecodeTimeOnlyCountsReportsThatReceivedVideo(row: ExampleRow) {
        var fed = reports(decode: ints(row["emptyDecodeMs"]), received: 0)
        fed += reports(decode: ints(row["decodeMs"])).map { ($0.0 + 1_000, $0.1) }

        #expect(overloads(fed) == positions(row["overloadedAfter"]))
    }

    @Test(arguments: rows("the hold-off boundary"))
    func noStepIsAskedForBeforeTheHoldOffEnds(row: ExampleRow) throws {
        let time = try #require(Int64(row["atMs"] ?? ""))
        var sut = OverloadDetector(holdOffUntilMs: 10_000)
        let late = ReceiverReport(received: 100, lost: 0, lateFrames: 2)
        _ = sut.isOverloaded(after: late, atMs: time - 2_000)
        _ = sut.isOverloaded(after: late, atMs: time - 1_000)

        #expect(sut.isOverloaded(after: late, atMs: time) == (row["overloaded"] == "true"))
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
