import Testing
import CastDomain
import TestSupport

@Suite
struct StreamConfigNegotiatorTests {
    static let rows = (try? ExamplesTable.load(
        feature: "sender/stream_config", outline: "resolution negotiation examples")) ?? []

    @Test func specTableIsLoaded() {
        #expect(Self.rows.count == 5)
    }

    @Test(arguments: rows)
    func negotiatedResolutionFitsSmallestLimit(row: ExampleRow) throws {
        let tv = Resolution(width: try row.int("tvWidth"), height: try row.int("tvHeight"))
        let mac = Resolution(width: try row.int("macWidth"), height: try row.int("macHeight"))
        let profile = try #require(StreamProfile(rawValue: try row.string("profile")))

        let result = StreamConfigNegotiator.resolution(tv: tv, mac: mac, profile: profile)

        #expect(result == Resolution(width: try row.int("width"), height: try row.int("height")))
    }
}
