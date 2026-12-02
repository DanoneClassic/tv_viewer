import Testing
import CastDomain

@Suite
struct PresentationTimeTests {
    @Test(arguments: [
        (Int64(0), Int32(600), Int64(0)),
        (1, 60, 16_666),
        (90_000, 90_000, 1_000_000),
        (3, 2, 1_500_000),
        (-1, 1_000, -1_000),
    ])
    func convertsARationalTimeToMicroseconds(value: Int64, timescale: Int32, micros: Int64) {
        #expect(PresentationTime.microseconds(value: value, timescale: timescale) == micros)
    }

    /// Capture timestamps are host time in nanoseconds; `value * 1_000_000` would overflow after
    /// about 2.5 hours of uptime.
    @Test func hostTimeAfterWeeksOfUptimeDoesNotOverflow() {
        let threeWeeksNs: Int64 = 21 * 86_400 * 1_000_000_000 + 123_456_789
        let threeWeeksUs: Int64 = 21 * 86_400 * 1_000_000 + 123_456

        let micros = PresentationTime.microseconds(value: threeWeeksNs, timescale: 1_000_000_000)

        #expect(micros == threeWeeksUs)
    }

    @Test(arguments: [Int32(0), -1])
    func invalidTimescaleHasNoTime(timescale: Int32) {
        #expect(PresentationTime.microseconds(value: 10, timescale: timescale) == nil)
    }
}
