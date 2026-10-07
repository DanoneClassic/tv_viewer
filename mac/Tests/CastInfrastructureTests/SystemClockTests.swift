import CastDomain
import Testing
@testable import CastInfrastructure

@Suite struct SystemClockTests {
    @Test(arguments: [
        (UInt64(0), Int64(0)),
        (999_999, 0),
        (1_000_000, 1),
        (1_999_999, 1),
        (5_000_000_000, 5_000),
    ])
    func nanosecondsAreWholeMilliseconds(nanoseconds: UInt64, milliseconds: Int64) {
        #expect(SystemClock.milliseconds(fromNanoseconds: nanoseconds) == milliseconds)
    }

    @Test func timeNeverRunsBackwardsAndAdvancesWithRealTime() async throws {
        let clock: any MonotonicClock = SystemClock()
        let before = clock.nowMs()
        try await Task.sleep(for: .milliseconds(30))
        let after = clock.nowMs()

        #expect(after - before >= 25)
        #expect(after - before < 1_000)
    }
}
