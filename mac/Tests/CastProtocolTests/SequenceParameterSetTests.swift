import CastProtocol
import Foundation
import Testing
import TestSupport

/// T8.3: what an SPS says about range and colour (docs/protocol.md §3.2), per specs/vectors/sps_vui.json.
@Suite struct SequenceParameterSetTests {
    static let vectors = try! GoldenVectors.load("sps_vui")

    @Test(arguments: vectors)
    func theVideoSignalIsReadAsTheVectorSays(_ vector: GoldenCase) throws {
        let nal = try vector.input.hexData("hex")

        if vector.expected["error"] != nil {
            #expect(throws: SequenceParameterSetError.unreadable) { try SequenceParameterSet.videoSignal(ofNAL: nal) }
            return
        }
        let signal = try SequenceParameterSet.videoSignal(ofNAL: nal)
        guard let expected = vector.expected["videoSignal"], expected != .null else {
            #expect(signal == nil)
            return
        }
        #expect(signal == VideoSignal(
            fullRange: try expected.bool("fullRange"),
            colour: ColourDescription(
                primaries: try expected.int("primaries"), transfer: try expected.int("transfer"),
                matrix: try expected.int("matrix"))))
    }

    @Test func limitedRangeBt709IsWhatTheReceiverExpects() {
        let bt709 = VideoSignal(fullRange: false, colour: ColourDescription(primaries: 1, transfer: 1, matrix: 1))

        #expect(bt709.isLimitedRangeBT709)
        #expect(!VideoSignal(fullRange: true, colour: bt709.colour).isLimitedRangeBT709)
        #expect(!VideoSignal(fullRange: false, colour: nil).isLimitedRangeBT709)
        #expect(!VideoSignal(fullRange: false, colour: ColourDescription(primaries: 1, transfer: 1, matrix: 6)).isLimitedRangeBT709)
    }

    @Test func anEmptyNalIsUnreadable() {
        #expect(throws: SequenceParameterSetError.unreadable) { try SequenceParameterSet.videoSignal(ofNAL: Data()) }
    }

    /// 0x000003 is an emulation prevention byte: the 03 is not part of the SPS bits.
    @Test func emulationPreventionBytesAreRemoved() {
        #expect(SequenceParameterSet.rbsp(Data([0x67, 0x00, 0x00, 0x03, 0x01, 0x00, 0x00, 0x03])) == Data([0x67, 0x00, 0x00, 0x01, 0x00, 0x00]))
    }
}
