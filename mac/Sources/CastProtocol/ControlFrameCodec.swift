import Foundation

/// Encodes a `ControlMessage` into a wire frame (`docs/protocol.md` §2.1):
/// a 4-byte big-endian length (counting the type byte plus payload), the
/// 1-byte type, then the UTF-8 JSON payload.
public enum ControlFrameCodec {
    public static func encode(_ message: ControlMessage) -> Data {
        let payload = payloadData(of: message)
        var frame = Data(capacity: 4 + 1 + payload.count)
        frame.appendBigEndian(UInt32(1 + payload.count))
        frame.append(message.typeCode)
        frame.append(payload)
        return frame
    }

    /// The JSON payload bytes for `message`. Internal (not private) so
    /// tests can reconstruct a decoded message's fields for comparison
    /// against a vector, without duplicating the encoding logic.
    static func payloadData(of message: ControlMessage) -> Data {
        switch message {
        case .hello(let p): return encoded(p)
        case .helloAck(let p): return encoded(p)
        case .pairConfirm(let p): return encoded(p)
        case .pairResult(let p): return encoded(p)
        case .streamStart(let p): return encoded(p)
        case .streamStarted(let p): return encoded(p)
        case .streamStop(let p): return encoded(p)
        case .keyframeRequest(let p): return encoded(p)
        case .receiverReport(let p): return encoded(p)
        case .streamReconfigure(let p): return encoded(p)
        case .ping(let p): return encoded(p)
        case .pong(let p): return encoded(p)
        case .bye(let p): return encoded(p)
        case .unknown(_, let payload): return payload
        }
    }

    private static func encoded<T: Encodable>(_ value: T) -> Data {
        (try? JSONEncoder().encode(value)) ?? Data()
    }
}
