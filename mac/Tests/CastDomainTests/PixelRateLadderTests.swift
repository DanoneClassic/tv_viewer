import CastDomain
import Testing
import TestSupport

private func rows(_ outline: String) -> [ExampleRow] {
    (try? ExamplesTable.load(feature: "sender/pixel_rate_adaptation", outline: outline)) ?? []
}

/// docs/protocol.md §5.1 "Pixel-rate adaptation": the rungs below the negotiated stream, each with a
/// lower pixel rate, at most two of them, and a bitrate scaled down with the pixel rate.
@Suite struct PixelRateLadderTests {
    @Test(arguments: rows("the ladder below the negotiated stream"))
    func theLadderLowersThePixelRateAndTheBitrateWithIt(row: ExampleRow) throws {
        let number = { (key: String) throws -> Int in try #require(Int(row[key] ?? "")) }
        let tv = Resolution(width: try number("tvWidth"), height: try number("tvHeight"))
        let maxBitrate = try number("maxBitrate")
        let negotiated = StreamConfig(
            codec: "h264", resolution: Resolution(width: try number("streamWidth"), height: try number("streamHeight")),
            fps: try number("streamFps"), bitrate: maxBitrate, maxBitrate: maxBitrate)

        let ladder = StreamConfigNegotiator.ladder(from: negotiated, tv: tv)

        #expect(ladder.map { "\($0.resolution.width)x\($0.resolution.height)@\($0.fps):\($0.bitrate)" }
            .joined(separator: " > ") == row["rungs"])
        #expect(ladder.allSatisfy { $0.maxBitrate == $0.bitrate && $0.codec == "h264" })
    }
}
