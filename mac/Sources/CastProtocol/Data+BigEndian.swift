import Foundation

/// Big-endian integer helpers used by the wire codecs. `docs/protocol.md`
/// §0: "All multi-byte integers are big-endian." These operate relative to
/// `startIndex` so they work correctly on `Data` slices that do not start
/// at absolute index 0.
extension Data {
    func readUInt16BE(at offset: Int) -> UInt16 {
        let i = index(startIndex, offsetBy: offset)
        let hi = UInt16(self[i])
        let lo = UInt16(self[index(after: i)])
        return (hi << 8) | lo
    }

    func readUInt32BE(at offset: Int) -> UInt32 {
        let i = index(startIndex, offsetBy: offset)
        var value: UInt32 = 0
        for byteOffset in 0..<4 {
            value = (value << 8) | UInt32(self[index(i, offsetBy: byteOffset)])
        }
        return value
    }

    mutating func appendBigEndian(_ value: UInt16) {
        append(UInt8(value >> 8))
        append(UInt8(value & 0xff))
    }

    mutating func appendBigEndian(_ value: UInt32) {
        append(UInt8((value >> 24) & 0xff))
        append(UInt8((value >> 16) & 0xff))
        append(UInt8((value >> 8) & 0xff))
        append(UInt8(value & 0xff))
    }
}
