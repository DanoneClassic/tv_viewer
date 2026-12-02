import Testing
import CastDomain
import TestSupport

@Suite
struct StreamConfigNegotiatorTests {
    static let rows = (try? ExamplesTable.load(
        feature: "sender/stream_config", outline: "resolution negotiation examples")) ?? []

    @Test func specTableIsLoaded() {
        #expect(Self.rows.count == 6)
    }

    @Test(arguments: rows)
    func negotiatedResolutionFitsSmallestLimit(row: ExampleRow) throws {
        let tv = Resolution(width: try row.int("tvWidth"), height: try row.int("tvHeight"))
        let mac = Resolution(width: try row.int("macWidth"), height: try row.int("macHeight"))
        let profile = try #require(StreamProfile(rawValue: try row.string("profile")))

        let result = StreamConfigNegotiator.resolution(tv: tv, mac: mac, profile: profile)

        #expect(result == Resolution(width: try row.int("width"), height: try row.int("height")))
    }

    static let startRows = (try? ExamplesTable.load(
        feature: "sender/stream_config",
        outline: "the start bitrate is capped at 12 Mbps and the ceiling is the profile's")) ?? []

    @Test func startBitrateTableIsLoaded() {
        #expect(Self.startRows.count == 3)
    }

    @Test(arguments: startRows)
    func streamStartsAtTheLowerOfCeilingAndSafeStart(row: ExampleRow) throws {
        let profile = try #require(StreamProfile(rawValue: try row.string("profile")))

        let config = try StreamConfigNegotiator.negotiate(
            tvDisplay: Resolution(width: 3840, height: 2160), tvVideoCodecs: ["h264"],
            macDisplay: Resolution(width: 3024, height: 1964), profile: profile)

        #expect(config.bitrate == (try row.int("startBitrate")))
        #expect(config.maxBitrate == (try row.int("maxBitrate")))
    }
}
