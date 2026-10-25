import Testing
import CastDomain
import TestSupport

private func rows(_ outline: String) -> [ExampleRow] {
    (try? ExamplesTable.load(feature: "sender/bitrate_control", outline: outline)) ?? []
}

private func bps(_ mbps: String) throws -> Int {
    Int((try #require(Double(mbps)) * 1_000_000).rounded())
}

/// A report of `lossPercent` % over 1000 packets (one decimal of precision is enough for the spec).
private func report(lossPercent: String, lateFrames: Int = 0) throws -> ReceiverReport {
    let lost = Int((try #require(Double(lossPercent)) * 10).rounded())
    return ReceiverReport(received: 1000 - lost, lost: lost, lateFrames: lateFrames)
}

private func clean() -> ReceiverReport {
    ReceiverReport(received: 100, lost: 0, lateFrames: 0)
}

private func controller(_ mbps: String, _ profile: String) throws -> BitrateController {
    BitrateController(
        bitrate: try bps(mbps), profile: try #require(StreamProfile(rawValue: profile)))
}

@Suite
struct BitrateControllerTests {
    static let boundary = rows("the 2% loss boundary decides whether the bitrate decreases")
    static let floor = rows("the multiplicative decrease is clamped at the 2 Mbps floor")
    static let increase = rows("the increase fires only on the third consecutive clean report, and stays under the cap")
    static let streak = rows("an interrupting non-zero-loss report resets the consecutive-clean-report count")

    static let fastBackOff = rows("the 10% loss boundary decides between the 0.8x and the 0.5x decrease")

    @Test func specTablesAreLoaded() {
        #expect(Self.boundary.count == 5)
        #expect(Self.floor.count == 3)
        #expect(Self.increase.count == 6)
        #expect(Self.streak.count == 2)
    }

    @Test(arguments: boundary)
    func lossAboveTwoPercentOrLateFramesDecreasesBy20Percent(row: ExampleRow) throws {
        var sut = try controller("10", "lowLatency")
        sut.handle(try report(lossPercent: try row.string("lossPercent"), lateFrames: try row.int("lateFrames")))
        #expect(sut.bitrate == (try bps(try row.string("newMbps"))))
    }

    @Test func fastBackOffTableIsLoaded() {
        #expect(Self.fastBackOff.count == 6)
    }

    @Test(arguments: fastBackOff)
    func lossAboveTenPercentHalvesTheBitrate(row: ExampleRow) throws {
        var sut = try controller(try row.string("currentMbps"), "lowLatency")
        sut.handle(try report(lossPercent: try row.string("lossPercent"), lateFrames: try row.int("lateFrames")))
        #expect(sut.bitrate == (try bps(try row.string("newMbps"))))
    }

    @Test(arguments: floor)
    func decreaseNeverGoesBelowTwoMbps(row: ExampleRow) throws {
        var sut = try controller(try row.string("currentMbps"), "lowLatency")
        sut.handle(try report(lossPercent: "2.1"))
        #expect(sut.bitrate == (try bps(try row.string("newMbps"))))
    }

    @Test(arguments: increase)
    func thirdConsecutiveCleanReportAddsOneMbpsUpToProfileMax(row: ExampleRow) throws {
        var sut = try controller(try row.string("currentMbps"), try row.string("profile"))
        for _ in 0..<(try row.int("cleanReports")) { sut.handle(clean()) }
        #expect(sut.bitrate == (try bps(try row.string("newMbps"))))
    }

    @Test(arguments: streak)
    func nonZeroLossReportResetsCleanStreak(row: ExampleRow) throws {
        var sut = try controller("8", "lowLatency")
        sut.handle(clean())
        sut.handle(clean())
        sut.handle(try report(lossPercent: "0.5"))
        for _ in 0..<(try row.int("followingClean")) { sut.handle(clean()) }
        #expect(sut.bitrate == (try bps(try row.string("newMbps"))))
    }
}
