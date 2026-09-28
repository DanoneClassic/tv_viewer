import Foundation

/// AVCC (length-prefixed, as VideoToolbox emits) to Annex-B (start codes,
/// docs/protocol.md §3.2).
public enum AnnexB {
    public enum Error: Swift.Error, Equatable, Sendable {
        case truncated
        case unsupportedLengthSize(Int)
    }

    private static let startCode = Data([0, 0, 0, 1])

    /// `parameterSets` (SPS, PPS in order) are written before the NALs; the
    /// caller passes them on keyframes only.
    public static func convert(
        avcc: Data,
        nalLengthSize: Int = 4,
        parameterSets: [Data] = []
    ) throws -> Data {
        guard (1...4).contains(nalLengthSize) else {
            throw Error.unsupportedLengthSize(nalLengthSize)
        }
        var output = Data()
        for set in parameterSets {
            output.append(startCode)
            output.append(set)
        }
        var offset = avcc.startIndex
        while offset < avcc.endIndex {
            let payloadStart = offset + nalLengthSize
            guard payloadStart <= avcc.endIndex else { throw Error.truncated }
            let length = avcc[offset..<payloadStart].reduce(0) { $0 << 8 | Int($1) }
            guard length <= avcc.endIndex - payloadStart else { throw Error.truncated }
            output.append(startCode)
            output.append(avcc[payloadStart..<payloadStart + length])
            offset = payloadStart + length
        }
        return output
    }
}
