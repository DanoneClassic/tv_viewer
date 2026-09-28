import Foundation

/// The media stream a `MediaPacket` belongs to (`docs/protocol.md` §3.1,
/// wire field `strm`).
public enum MediaStream: UInt8, Sendable, Equatable {
    case video = 0
    case audio = 1
}

/// The 16-byte header of a UDP media packet (`docs/protocol.md` §3.1).
///
/// Reserved flag bits (2-7) are never represented here: the decoder drops
/// them and the encoder never emits them, so a header round-tripped
/// through `encode()`/`decode(_:)` always carries a clean flags byte.
public struct MediaPacketHeader: Sendable, Equatable {
    static let wireVersion = UInt8(ProtocolVersion.current)
    static let byteCount = 16

    private static let keyframeBit: UInt8 = 0x01
    private static let codecConfigBit: UInt8 = 0x02

    public var stream: MediaStream
    public var keyframe: Bool
    public var codecConfig: Bool
    public var sequence: UInt16
    public var frameId: UInt32
    public var timestamp: UInt32
    public var fragmentIndex: UInt16
    public var fragmentCount: UInt16

    public init(
        stream: MediaStream,
        keyframe: Bool = false,
        codecConfig: Bool = false,
        sequence: UInt16,
        frameId: UInt32,
        timestamp: UInt32,
        fragmentIndex: UInt16,
        fragmentCount: UInt16
    ) {
        self.stream = stream
        self.keyframe = keyframe
        self.codecConfig = codecConfig
        self.sequence = sequence
        self.frameId = frameId
        self.timestamp = timestamp
        self.fragmentIndex = fragmentIndex
        self.fragmentCount = fragmentCount
    }

    private var flagsByte: UInt8 {
        (keyframe ? Self.keyframeBit : 0) | (codecConfig ? Self.codecConfigBit : 0)
    }

    func encode(into data: inout Data) {
        data.append((Self.wireVersion << 4) | stream.rawValue)
        data.append(flagsByte)
        data.appendBigEndian(sequence)
        data.appendBigEndian(frameId)
        data.appendBigEndian(timestamp)
        data.appendBigEndian(fragmentIndex)
        data.appendBigEndian(fragmentCount)
    }

    /// Decodes the fixed 16-byte header from the front of `data`. The
    /// caller (`MediaPacket.decode`) guarantees `data.count >= byteCount`.
    static func decode(from data: Data) throws -> MediaPacketHeader {
        let versionAndStream = data[data.startIndex]
        let version = versionAndStream >> 4
        guard version == wireVersion else { throw MediaPacketError.badVersion }

        guard let stream = MediaStream(rawValue: versionAndStream & 0x0f) else { throw MediaPacketError.badStream }

        let flags = data[data.index(after: data.startIndex)]
        let fragmentIndex = data.readUInt16BE(at: 12)
        let fragmentCount = data.readUInt16BE(at: 14)
        guard fragmentCount >= 1, fragmentIndex < fragmentCount else { throw MediaPacketError.badFragment }

        return MediaPacketHeader(
            stream: stream,
            keyframe: flags & keyframeBit != 0,
            codecConfig: flags & codecConfigBit != 0,
            sequence: data.readUInt16BE(at: 2),
            frameId: data.readUInt32BE(at: 4),
            timestamp: data.readUInt32BE(at: 8),
            fragmentIndex: fragmentIndex,
            fragmentCount: fragmentCount
        )
    }
}

/// Errors from decoding a `MediaPacket`, one per `specs/README.md` error
/// code (`truncated`, `bad_version`, `bad_stream`, `bad_fragment`).
public enum MediaPacketError: Error, Equatable, Sendable, CustomStringConvertible {
    case truncated
    case badVersion
    case badStream
    case badFragment

    public var description: String {
        switch self {
        case .truncated: return "MediaPacketError: datagram shorter than the 16-byte header"
        case .badVersion: return "MediaPacketError: wire version is not 1"
        case .badStream: return "MediaPacketError: strm field is neither 0 (video) nor 1 (audio)"
        case .badFragment: return "MediaPacketError: requires fragmentCount >= 1 and fragmentIndex < fragmentCount"
        }
    }
}

/// A UDP media packet: a `MediaPacketHeader` plus its fragment payload
/// (`docs/protocol.md` §3.1).
public struct MediaPacket: Sendable, Equatable {
    public var header: MediaPacketHeader
    public var payload: Data

    public init(header: MediaPacketHeader, payload: Data) {
        self.header = header
        self.payload = payload
    }

    public func encode() -> Data {
        var data = Data(capacity: MediaPacketHeader.byteCount + payload.count)
        header.encode(into: &data)
        data.append(payload)
        return data
    }

    public static func decode(_ data: Data) throws -> MediaPacket {
        guard data.count >= MediaPacketHeader.byteCount else { throw MediaPacketError.truncated }
        let header = try MediaPacketHeader.decode(from: data)
        let payloadStart = data.index(data.startIndex, offsetBy: MediaPacketHeader.byteCount)
        let payload = data.subdata(in: payloadStart..<data.endIndex)
        return MediaPacket(header: header, payload: payload)
    }
}
