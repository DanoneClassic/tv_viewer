import Foundation
import Testing
import TestSupport
@testable import CastProtocol

private func samples(_ channel: JSONValue) throws -> [Float] {
    try channel.array().map { value in
        if case .string(let token) = value {
            switch token {
            case "NaN": return Float.nan
            case "Infinity": return Float.infinity
            case "-Infinity": return -Float.infinity
            default: throw JSONValueError.typeMismatch(key: "sample", expected: "number or NaN/Infinity", value: value)
            }
        }
        guard case .number(let number) = value else {
            throw JSONValueError.typeMismatch(key: "sample", expected: "number", value: value)
        }
        return Float(number)
    }
}

private func hex(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined()
}

/// docs/protocol.md §3.3: ScreenCaptureKit hands out Float32 planar audio, the wire carries
/// S16LE interleaved. The rule is pinned by `specs/vectors/pcm_convert.json`.
@Suite struct PCMConverterTests {
    @Test(arguments: try GoldenVectors.load("pcm_convert"))
    func matchesGoldenVector(golden: GoldenCase) throws {
        let channels = try golden.input.array("channels").map(samples)

        #expect(hex(PCMConverter.s16leInterleaved(planar: channels)) == (try golden.expected.string("hex")))
    }

    @Test func channelsOfUnequalLengthAreCutToTheShortest() {
        let data = PCMConverter.s16leInterleaved(planar: [[0.5, 0.5], [-0.5]])

        #expect(hex(data) == "004000c0")
    }

    @Test func noChannelsGiveNoBytes() {
        #expect(PCMConverter.s16leInterleaved(planar: []).isEmpty)
    }
}
