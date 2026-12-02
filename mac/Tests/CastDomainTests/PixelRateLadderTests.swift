import CastDomain
import Testing
import TestSupport

private func rows(_ outline: String) -> [ExampleRow] {
    (try? ExamplesTable.load(feature: "sender/pixel_rate_adaptation", outline: outline)) ?? []
}

private func ladder(_ row: ExampleRow) throws -> [StreamConfig] {
    let number = { (key: String) throws -> Int in try #require(Int(row[key] ?? "")) }
    let tv = Resolution(width: try number("tvWidth"), height: try number("tvHeight"))
    let maxBitrate = try number("maxBitrate")
    // The negotiated stream starts at the lower of its ceiling and the safe start, as negotiate() does.
    let negotiated = StreamConfig(
        codec: "h264", resolution: Resolution(width: try number("streamWidth"), height: try number("streamHeight")),
        fps: try number("streamFps"), bitrate: min(maxBitrate, StreamConfigNegotiator.safeStartBitrate),
        maxBitrate: maxBitrate)
    return StreamConfigNegotiator.ladder(from: negotiated, tv: tv)
}

private func describe(_ rungs: [StreamConfig], _ value: (StreamConfig) -> Int, withShape: Bool) -> String {
    rungs.map { withShape ? "\($0.resolution.width)x\($0.resolution.height)@\($0.fps):\(value($0))" : "\(value($0))" }
        .joined(separator: " > ")
}

/// docs/protocol.md §5.1 "Pixel-rate adaptation": the rungs below the negotiated stream, each with a
/// lower pixel rate, at most two of them, and a bitrate scaled down with the pixel rate.
@Suite struct PixelRateLadderTests {
    @Test(arguments: rows("the ladder below the negotiated stream"))
    func theLadderLowersThePixelRateAndTheBitrateWithIt(row: ExampleRow) throws {
        let rungs = try ladder(row)

        #expect(describe(rungs, { $0.bitrate }, withShape: true) == row["rungs"])
        #expect(rungs.allSatisfy { $0.bitrate == min($0.maxBitrate, 12_000_000) && $0.codec == "h264" })
    }

    @Test(arguments: rows("a rung whose scaled ceiling is above 12 Mbps still starts at 12 Mbps"))
    func aRungStartsAtTheLowerOfItsCeilingAndTwelveMbps(row: ExampleRow) throws {
        let rungs = try ladder(row)

        #expect(describe(rungs, { $0.bitrate }, withShape: true) == row["rungs"])
        #expect(describe(rungs, { $0.maxBitrate }, withShape: false) == row["ceilings"])
    }
}
