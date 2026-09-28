import Foundation
import Testing
import TestSupport
@testable import CastProtocol

private func hexData(_ hex: String) throws -> Data {
    try #require(hex.count % 2 == 0)
    var bytes: [UInt8] = []
    var index = hex.startIndex
    while index < hex.endIndex {
        let next = hex.index(index, offsetBy: 2)
        bytes.append(try #require(UInt8(hex[index..<next], radix: 16)))
        index = next
    }
    return Data(bytes)
}

private func hexString(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined()
}

private func errorCode(_ error: AnnexB.Error) -> String {
    switch error {
    case .truncated: "truncated"
    case .unsupportedLengthSize: "unsupported_length_size"
    }
}

/// Runs one conversion and returns either the output hex or `error:<code>`.
private func outcome(avcc: Data, size: Int, sets: [Data]) throws -> String {
    do {
        return hexString(try AnnexB.convert(avcc: avcc, nalLengthSize: size, parameterSets: sets))
    } catch let error as AnnexB.Error {
        return "error:" + errorCode(error)
    }
}

private let outlines = [
    "length fields become start codes",
    "length field width",
    "big-endian length values",
    "keyframe parameter sets",
    "zero-length NAL",
    "truncated input",
]

private func featureRows() throws -> [ExampleRow] {
    try outlines.flatMap { try ExamplesTable.load(feature: "sender/annexb_conversion", outline: $0) }
}

@Suite struct AnnexBSpecTests {
    @Test(arguments: try GoldenVectors.load("annexb"))
    func matchesGoldenVector(golden: GoldenCase) throws {
        let sets = try golden.input.array("parameterSetsHex").map { try $0.hexData() }

        let actual = try outcome(
            avcc: try golden.input.hexData("avccHex"),
            size: try golden.input.int("nalLengthSize"),
            sets: sets
        )

        let expected = try golden.expected["hex"].map { try $0.string() }
            ?? "error:" + (try golden.expected.string("error"))
        #expect(actual == expected)
    }

    @Test(arguments: try featureRows())
    func matchesFeatureExample(row: ExampleRow) throws {
        let sets = try row.string("sets").split(separator: ",").map { try hexData(String($0)) }

        let actual = try outcome(
            avcc: try hexData(try row.string("avcc")),
            size: try row.int("size"),
            sets: sets
        )

        #expect(actual == (try row.string("result")))
    }

    @Test func featureFileHasEveryOutlineWithRows() throws {
        for title in outlines {
            #expect(try !ExamplesTable.load(feature: "sender/annexb_conversion", outline: title).isEmpty)
        }
    }

    // Hand-derived from the AVCC layout (ISO 14496-15), independent of the code.
    @Test(arguments: [
        (1, "0141", "0000000141"),            // len=0x01, NAL 41
        (2, "00024101", "000000014101"),      // len=0x0002, NAL 41 01
        (4, "000000036501" + "02", "00000001650102"),
        (4, "00000000", "00000001"),           // zero-length NAL: bare start code
    ])
    func handDerivedLayouts(size: Int, avcc: String, annexB: String) throws {
        #expect(try outcome(avcc: try hexData(avcc), size: size, sets: []) == annexB)
    }

    @Test(arguments: ["00", "000000", "000000034101"])
    func handDerivedTruncation(avcc: String) throws {
        #expect(try outcome(avcc: try hexData(avcc), size: 4, sets: []) == "error:truncated")
    }
}
