import Foundation
import Testing
@testable import CastProtocol

private let startCode: [UInt8] = [0, 0, 0, 1]

@Suite struct AnnexBTests {
    @Test func replacesLengthPrefixWithStartCode() throws {
        let avcc = Data([0, 0, 0, 3, 0x65, 0xAA, 0xBB])

        let annexB = try AnnexB.convert(avcc: avcc)

        #expect(Array(annexB) == startCode + [0x65, 0xAA, 0xBB])
    }

    @Test func convertsEveryNalOfTheAccessUnitInOrder() throws {
        let avcc = Data([0, 0, 0, 2, 0x41, 0x01, 0, 0, 0, 1, 0x06])

        let annexB = try AnnexB.convert(avcc: avcc)

        let expected: [UInt8] = startCode + [0x41, 0x01] + startCode + [0x06]
        #expect(Array(annexB) == expected)
    }

    @Test func prependsParameterSetsBeforeTheNals() throws {
        let sps = Data([0x67, 1, 2])
        let pps = Data([0x68, 3])
        let avcc = Data([0, 0, 0, 2, 0x65, 0x09])

        let annexB = try AnnexB.convert(avcc: avcc, parameterSets: [sps, pps])

        let expected: [UInt8] = startCode + [0x67, 1, 2] + startCode + [0x68, 3] + startCode + [0x65, 0x09]
        #expect(Array(annexB) == expected)
    }

    @Test func honoursNonDefaultLengthFieldSize() throws {
        let avcc = Data([0, 2, 0x41, 0x01])

        let annexB = try AnnexB.convert(avcc: avcc, nalLengthSize: 2)

        #expect(Array(annexB) == startCode + [0x41, 0x01])
    }

    @Test func emptyInputYieldsEmptyOutput() throws {
        #expect(try AnnexB.convert(avcc: Data()).isEmpty)
    }

    @Test func worksOnDataSlices() throws {
        let backing = Data([9, 9, 0, 0, 0, 1, 0x41])
        let slice = backing.dropFirst(2)

        #expect(Array(try AnnexB.convert(avcc: slice)) == startCode + [0x41])
    }

    @Test(arguments: [
        Data([0, 0, 0]),                      // length field cut short
        Data([0, 0, 0, 5, 0x41, 0x01]),       // payload shorter than declared
    ])
    func rejectsTruncatedInput(avcc: Data) {
        #expect(throws: AnnexB.Error.truncated) {
            try AnnexB.convert(avcc: avcc)
        }
    }

    @Test(arguments: [0, 5])
    func rejectsUnsupportedLengthFieldSize(size: Int) {
        #expect(throws: AnnexB.Error.unsupportedLengthSize(size)) {
            try AnnexB.convert(avcc: Data([0, 0, 0, 1, 0x41]), nalLengthSize: size)
        }
    }

    @Test func zeroLengthNalAtTheEndBecomesABareStartCode() throws {
        let annexB = try AnnexB.convert(avcc: Data([0, 0, 0, 0]))

        #expect(Array(annexB) == startCode)
    }

    @Test func readsMultiByteLengthFieldsBigEndian() throws {
        let payload = [UInt8](repeating: 0x55, count: 258)
        let avcc = Data([0, 0, 1, 2] + payload)

        let annexB = try AnnexB.convert(avcc: avcc)

        #expect(Array(annexB) == startCode + payload)
    }

    @Test func rejectsPayloadOneByteShorterThanDeclared() {
        #expect(throws: AnnexB.Error.truncated) {
            try AnnexB.convert(avcc: Data([0, 0, 0, 3, 0x41, 0x01]))
        }
    }

    @Test func truncationAfterAValidNalStillThrows() {
        #expect(throws: AnnexB.Error.truncated) {
            try AnnexB.convert(avcc: Data([0, 0, 0, 1, 0x41, 0, 0]))
        }
    }

    @Test func acceptsLengthFieldSizesOneAndFour() throws {
        #expect(Array(try AnnexB.convert(avcc: Data([1, 0x41]), nalLengthSize: 1)) == startCode + [0x41])
        #expect(Array(try AnnexB.convert(avcc: Data([0, 0, 0, 1, 0x41]), nalLengthSize: 4)) == startCode + [0x41])
    }
}
