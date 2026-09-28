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

    /// Table-driven mirror of `ControlMessageDecoding.decoders` in
    /// ControlFrameDecoder.swift: one small closure per known message type,
    /// each matching only its own case, keyed by that type's wire code.
    private static let payloadEncoders: [UInt8: @Sendable (ControlMessage) -> Data] = [
        ControlMessageType.hello.rawValue: { if case .hello(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.helloAck.rawValue: { if case .helloAck(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.pairConfirm.rawValue: { if case .pairConfirm(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.pairResult.rawValue: { if case .pairResult(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.streamStart.rawValue: { if case .streamStart(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.streamStarted.rawValue: { if case .streamStarted(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.streamStop.rawValue: { if case .streamStop(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.keyframeRequest.rawValue: { if case .keyframeRequest(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.receiverReport.rawValue: { if case .receiverReport(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.streamReconfigure.rawValue: { if case .streamReconfigure(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.ping.rawValue: { if case .ping(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.pong.rawValue: { if case .pong(let p) = $0 { encoded(p) } else { Data() } },
        ControlMessageType.bye.rawValue: { if case .bye(let p) = $0 { encoded(p) } else { Data() } },
    ]

    /// The JSON payload bytes for `message`. Internal (not private) so
    /// tests can reconstruct a decoded message's fields for comparison
    /// against a vector, without duplicating the encoding logic.
    static func payloadData(of message: ControlMessage) -> Data {
        if case .unknown(_, let payload) = message { return payload }
        return payloadEncoders[message.typeCode]?(message) ?? Data()
    }

    private static func encoded<T: Encodable>(_ value: T) -> Data {
        (try? JSONEncoder().encode(value)) ?? Data()
    }
}
