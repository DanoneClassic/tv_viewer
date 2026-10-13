import Testing
import CastDomain

/// The encoder rejects a presentation time that does not rise; a frame redelivered for a forced
/// keyframe repeats its capture time.
@Suite
struct RisingTimestampsTests {
    @Test(arguments: [
        ([Int64(100), 200, 300], [Int64(100), 200, 300]),
        ([-5], [-5]),
        ([100, 100], [100, 101]),
        ([100, 100, 100], [100, 101, 102]),
        ([100, 50], [100, 101]),
        ([100, 100, 150], [100, 101, 150]),
        ([100, 100, 101], [100, 101, 102]),
    ])
    func everyFrameIsStampedLaterThanTheOneBefore(captured: [Int64], stamped: [Int64]) {
        var timestamps = RisingTimestamps()

        let result = captured.map { timestamps.stamp($0) }

        #expect(result == stamped)
    }
}
