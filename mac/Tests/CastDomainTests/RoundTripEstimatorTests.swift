import CastDomain
import Testing

/// docs/protocol.md §4.10: RTT = now − t of the matching PONG, smoothed as an EWMA with α = 1/8.
@Suite struct RoundTripEstimatorTests {
    @Test func startsWithoutAnEstimate() {
        let estimator = RoundTripEstimator()
        #expect(estimator.smoothedMs == nil)
        #expect(estimator.roundedMs == nil)
    }

    @Test func theFirstSampleSeedsTheEstimate() {
        var estimator = RoundTripEstimator()
        let accepted = estimator.record(sentAt: 1_000, now: 1_024)
        #expect(accepted)
        #expect(estimator.smoothedMs == 24)
        #expect(estimator.roundedMs == 24)
    }

    /// Each row: the RTTs of consecutive PINGs (one second apart), then the smoothed value.
    @Test(arguments: [
        ([24, 8], 22.0),
        ([24, 8, 40], 24.25),
        ([10, 10, 10], 10.0),
    ] as [([Int64], Double)])
    func laterSamplesMoveTheEstimateByOneEighth(roundTrips: [Int64], expected: Double) {
        var estimator = RoundTripEstimator()
        for (index, rtt) in roundTrips.enumerated() {
            let sentAt = Int64(index + 1) * 1_000
            estimator.record(sentAt: sentAt, now: sentAt + rtt)
        }
        #expect(estimator.smoothedMs == expected)
    }

    /// Seed 24 ms, then one more sample: 24 + (second − 24) / 8.
    @Test(arguments: [(25, 24), (28, 25), (27, 24), (24, 24)] as [(Int64, Int)])
    func roundsToWholeMilliseconds(second: Int64, expected: Int) {
        var estimator = RoundTripEstimator()
        estimator.record(sentAt: 1_000, now: 1_024)
        estimator.record(sentAt: 2_000, now: 2_000 + second)
        #expect(estimator.roundedMs == expected)
    }

    /// A PONG that "arrives before it was sent" cannot be matched to a real PING.
    @Test func ignoresAPongFromTheFuture() {
        var estimator = RoundTripEstimator()
        estimator.record(sentAt: 1_000, now: 1_020)
        let accepted = estimator.record(sentAt: 2_001, now: 2_000)
        #expect(!accepted)
        #expect(estimator.smoothedMs == 20)
    }

    @Test func acceptsAPongAnsweredInTheSameMillisecond() {
        var estimator = RoundTripEstimator()
        let accepted = estimator.record(sentAt: 1_000, now: 1_000)
        #expect(accepted)
        #expect(estimator.smoothedMs == 0)
    }

    /// A late duplicate or reordered PONG would inflate the RTT.
    @Test(arguments: [(1_000, 2_900), (999, 3_000)] as [(Int64, Int64)])
    func ignoresAPongNotNewerThanTheLastOne(sentAt: Int64, now: Int64) {
        var estimator = RoundTripEstimator()
        estimator.record(sentAt: 1_000, now: 1_020)
        let accepted = estimator.record(sentAt: sentAt, now: now)
        #expect(!accepted)
        #expect(estimator.smoothedMs == 20)
    }

    @Test func anIgnoredFirstPongDoesNotSeedTheEstimate() {
        var estimator = RoundTripEstimator()
        estimator.record(sentAt: 2_000, now: 1_000)
        #expect(estimator.smoothedMs == nil)
    }
}
