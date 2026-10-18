import CastDomain
import Testing

private struct Rung: Sendable, CustomTestStringConvertible {
    let width: Int
    let height: Int
    let fps: Int
    let bitrate: Int

    var testDescription: String { "\(width)x\(height)@\(fps) \(bitrate)" }
}

private struct LadderRow: Sendable, CustomTestStringConvertible {
    let tv: Resolution
    let negotiated: StreamConfig
    let rungs: [Rung]

    init(tv: (Int, Int), stream: (Int, Int, Int), maxBitrate: Int, rungs: [Rung]) {
        self.tv = Resolution(width: tv.0, height: tv.1)
        negotiated = StreamConfig(
            codec: "h264", resolution: Resolution(width: stream.0, height: stream.1), fps: stream.2,
            bitrate: maxBitrate, maxBitrate: maxBitrate)
        self.rungs = rungs
    }

    var testDescription: String { rungs.map(\.testDescription).joined(separator: " > ") }
}

private let rows = [
    // 1080p60 → 1080p30 (half the pixels a second) → 720p30 (2/9 of them).
    LadderRow(tv: (1920, 1080), stream: (1920, 1080, 60), maxBitrate: 12_000_000, rungs: [
        Rung(width: 1920, height: 1080, fps: 60, bitrate: 12_000_000),
        Rung(width: 1920, height: 1080, fps: 30, bitrate: 6_000_000),
        Rung(width: 1280, height: 720, fps: 30, bitrate: 2_666_666),
    ]),
    // Already 30 fps: the first rung would change nothing, so the ladder goes straight to 720p.
    LadderRow(tv: (3840, 2160), stream: (3840, 2160, 30), maxBitrate: 50_000_000, rungs: [
        Rung(width: 3840, height: 2160, fps: 30, bitrate: 50_000_000),
        Rung(width: 1280, height: 720, fps: 30, bitrate: 5_555_555),
    ]),
    // Already 720p: only the frame rate can go down.
    LadderRow(tv: (1280, 720), stream: (1280, 720, 60), maxBitrate: 12_000_000, rungs: [
        Rung(width: 1280, height: 720, fps: 60, bitrate: 12_000_000),
        Rung(width: 1280, height: 720, fps: 30, bitrate: 6_000_000),
    ]),
    // A 16:10 TV keeps its shape at the lowest rung.
    LadderRow(tv: (1920, 1200), stream: (1920, 1200, 60), maxBitrate: 12_000_000, rungs: [
        Rung(width: 1920, height: 1200, fps: 60, bitrate: 12_000_000),
        Rung(width: 1920, height: 1200, fps: 30, bitrate: 6_000_000),
        Rung(width: 1152, height: 720, fps: 30, bitrate: 2_160_000),
    ]),
    // An odd TV shape is kept with even sides.
    LadderRow(tv: (1366, 768), stream: (1366, 768, 60), maxBitrate: 20_000_000, rungs: [
        Rung(width: 1366, height: 768, fps: 60, bitrate: 20_000_000),
        Rung(width: 1366, height: 768, fps: 30, bitrate: 10_000_000),
        Rung(width: 1280, height: 720, fps: 30, bitrate: 8_784_773),
    ]),
    // A stream limited below 720 lines by the Mac has no smaller rung.
    LadderRow(tv: (1366, 768), stream: (1280, 718, 60), maxBitrate: 12_000_000, rungs: [
        Rung(width: 1280, height: 718, fps: 60, bitrate: 12_000_000),
        Rung(width: 1280, height: 718, fps: 30, bitrate: 6_000_000),
    ]),
    // The bitrate of a rung never goes below the AIMD floor of 2 Mbps.
    LadderRow(tv: (1920, 1080), stream: (1920, 1080, 60), maxBitrate: 5_000_000, rungs: [
        Rung(width: 1920, height: 1080, fps: 60, bitrate: 5_000_000),
        Rung(width: 1920, height: 1080, fps: 30, bitrate: 2_500_000),
        Rung(width: 1280, height: 720, fps: 30, bitrate: 2_000_000),
    ]),
]

/// docs/protocol.md §5.1 "Pixel-rate adaptation": the rungs below the negotiated stream, each with a
/// lower pixel rate, at most two of them, and a bitrate scaled down with the pixel rate.
@Suite struct PixelRateLadderTests {
    @Test(arguments: rows)
    fileprivate func theLadderLowersThePixelRateAndTheBitrateWithIt(row: LadderRow) {
        let ladder = StreamConfigNegotiator.ladder(from: row.negotiated, tv: row.tv)

        #expect(ladder.map { Rung(width: $0.resolution.width, height: $0.resolution.height, fps: $0.fps, bitrate: $0.bitrate) }
            .map(\.testDescription) == row.rungs.map(\.testDescription))
        #expect(ladder.allSatisfy { $0.maxBitrate == $0.bitrate && $0.codec == "h264" })
    }
}
