import Foundation
import Testing
import TestSupport
@testable import CastProtocol

private struct FragmentRow: Sendable {
    let index: Int
    let count: Int
    let payloadLength: Int
    let sequence: Int?
}

private func fragmentCases() throws -> [GoldenCase] {
    try GoldenVectors.load("packetizer").filter { $0.input["frameSizeBytes"] != nil }
}

private func expectedRows(_ golden: GoldenCase) throws -> [FragmentRow] {
    try golden.expected.array("fragments").map { row in
        FragmentRow(
            index: try row.int("fragmentIndex"),
            count: try row.int("fragmentCount"),
            payloadLength: try row.int("payloadLength"),
            sequence: try? row.int("sequence")
        )
    }
}

private func frame(ofSize size: Int) -> Data {
    Data((0..<size).map { UInt8(truncatingIfNeeded: $0) })
}

@Suite struct PacketizerTests {
    @Test(arguments: try fragmentCases().filter { $0.input["startSequence"] == nil })
    func splitsFrameIntoVectorFragments(golden: GoldenCase) throws {
        var packetizer = Packetizer()
        let size = try golden.input.int("frameSizeBytes")

        let fragments = packetizer.packetize(frame(ofSize: size))

        let rows = try expectedRows(golden)
        #expect(fragments.map { Int($0.fragmentIndex) } == rows.map(\.index))
        #expect(fragments.map { Int($0.fragmentCount) } == rows.map(\.count))
        #expect(fragments.map(\.payload.count) == rows.map(\.payloadLength))
    }

    @Test func fragmentPayloadsConcatenateBackToTheFrame() {
        var packetizer = Packetizer()
        let original = frame(ofSize: 2369)

        let fragments = packetizer.packetize(original)

        #expect(fragments.reduce(Data()) { $0 + $1.payload } == original)
    }

    @Test(arguments: try fragmentCases().filter { $0.input["startSequence"] != nil })
    func sequenceNumbersWrapAtSixteenBits(golden: GoldenCase) throws {
        var packetizer = Packetizer(nextSequence: UInt16(try golden.input.int("startSequence")))

        let fragments = packetizer.packetize(frame(ofSize: try golden.input.int("frameSizeBytes")))

        #expect(fragments.map { Int($0.sequence) } == (try expectedRows(golden)).compactMap(\.sequence))
    }

    @Test func sequenceContinuesAcrossFrames() {
        var packetizer = Packetizer()

        let first = packetizer.packetize(frame(ofSize: 2369))
        let second = packetizer.packetize(frame(ofSize: 1))

        #expect(first.map(\.sequence) == [0, 1, 2])
        #expect(second.map(\.sequence) == [3])
    }

    @Test func allFragmentsOfAFrameShareItsFrameIdAndTheNextFrameGetsTheNext() {
        var packetizer = Packetizer(nextFrameId: 7)

        let first = packetizer.packetize(frame(ofSize: 2369))
        let second = packetizer.packetize(frame(ofSize: 1))

        #expect(first.map(\.frameId) == [7, 7, 7])
        #expect(second.map(\.frameId) == [8])
    }

    @Test func frameIdWrapsFromMaxToZero() throws {
        let golden = try #require(try GoldenVectors.load("packetizer").first { $0.input["frameId"] != nil })
        var packetizer = Packetizer(nextFrameId: UInt32(try golden.input.int("frameId")))

        _ = packetizer.packetize(frame(ofSize: 1))

        #expect(Int(packetizer.nextFrameId) == (try golden.expected.int("nextFrameId")))
    }

    @Test func emptyFrameProducesNoPacketsAndKeepsCounters() {
        var packetizer = Packetizer(nextSequence: 5, nextFrameId: 9)

        let fragments = packetizer.packetize(Data())

        #expect(fragments.isEmpty)
        #expect(packetizer.nextSequence == 5)
        #expect(packetizer.nextFrameId == 9)
    }
}
