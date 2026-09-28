import Testing
import CastDomain

@Suite
struct BitrateControllerEdgeTests {
    private let clean = ReceiverReport(received: 100, lost: 0, lateFrames: 0)
    private let lossy = ReceiverReport(received: 90, lost: 10, lateFrames: 0)

    private func make(_ bitrate: Int = 8_000_000) -> BitrateController {
        BitrateController(bitrate: bitrate, profile: .lowLatency)
    }

    @Test func reportWithoutPacketsIsIgnoredEvenWithLateFrames() {
        var sut = make()
        #expect(sut.handle(ReceiverReport(received: 0, lost: 0, lateFrames: 5)) == nil)
        #expect(sut.bitrate == 8_000_000)
    }

    @Test func emptyReportDoesNotResetCleanStreak() {
        var sut = make()
        sut.handle(clean)
        sut.handle(clean)
        sut.handle(ReceiverReport(received: 0, lost: 0, lateFrames: 0))
        #expect(sut.handle(clean) == 9_000_000)
    }

    @Test func handleReturnsNewBitrateOnlyWhenChanged() {
        var sut = make()
        #expect(sut.handle(clean) == nil)
        #expect(sut.handle(lossy) == 6_400_000)
        #expect(sut.handle(ReceiverReport(received: 100, lost: 0, lateFrames: 1)) == 5_120_000)
    }

    @Test func returnsNilAtTheFloor() {
        var sut = make(2_000_000)
        #expect(sut.handle(lossy) == nil)
    }

    @Test func returnsNilAtTheCeiling() {
        var sut = make(12_000_000)
        sut.handle(clean)
        sut.handle(clean)
        #expect(sut.handle(clean) == nil)
    }

    @Test func nextIncreaseNeedsAnotherThreeCleanReports() {
        var sut = make()
        for _ in 0..<3 { sut.handle(clean) }
        sut.handle(clean)
        sut.handle(clean)
        #expect(sut.bitrate == 9_000_000)
        sut.handle(clean)
        #expect(sut.bitrate == 10_000_000)
    }

    @Test func decreaseResetsCleanStreak() {
        var sut = make()
        sut.handle(clean)
        sut.handle(clean)
        sut.handle(lossy)
        sut.handle(clean)
        sut.handle(clean)
        #expect(sut.bitrate == 6_400_000)
        sut.handle(clean)
        #expect(sut.bitrate == 7_400_000)
    }

    @Test func lateFramesOnOtherwiseCleanReportResetStreak() {
        var sut = make()
        sut.handle(clean)
        sut.handle(clean)
        sut.handle(ReceiverReport(received: 100, lost: 0, lateFrames: 1))
        sut.handle(clean)
        sut.handle(clean)
        #expect(sut.bitrate == 6_400_000)
    }

    @Test func decreaseKeepsPrecisionForOddBitrates() {
        var sut = make(5_000_001)
        sut.handle(lossy)
        #expect(sut.bitrate == 4_000_000)
    }

    @Test(arguments: [(1, 2_000_000), (5_000_000, 5_000_000), (99_000_000, 12_000_000)])
    func initialBitrateIsClampedIntoProfileRange(initial: Int, expected: Int) {
        #expect(make(initial).bitrate == expected)
    }

    @Test func lossExactlyAtTwoPercentIsNotADecreaseButBreaksTheStreak() {
        var sut = make()
        sut.handle(clean)
        sut.handle(clean)
        sut.handle(ReceiverReport(received: 98, lost: 2, lateFrames: 0))
        sut.handle(clean)
        #expect(sut.bitrate == 8_000_000)
    }
}
