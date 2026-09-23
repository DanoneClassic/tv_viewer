import Foundation

/// Errors from decoding a control frame, one per `specs/README.md` error
/// code (`bad_length`, `oversize`, `bad_payload`).
public enum ControlFrameError: Error, Equatable, Sendable, CustomStringConvertible {
    case badLength
    case oversize
    case badPayload

    public var description: String {
        switch self {
        case .badLength: return "ControlFrameError: declared length must be >= 1"
        case .oversize: return "ControlFrameError: declared length exceeds the 65536 maximum"
        case .badPayload: return "ControlFrameError: payload is not valid JSON, or is missing a required field"
        }
    }
}

/// Table-driven mapping from a control message's wire type byte to its
/// JSON payload decoder (`docs/protocol.md` §2.2).
private enum ControlMessageDecoding {
    private static let decoders: [UInt8: @Sendable (Data) -> Result<ControlMessage, ControlFrameError>] = [
        ControlMessageType.hello.rawValue: { decode($0, HelloPayload.self, ControlMessage.hello) },
        ControlMessageType.helloAck.rawValue: { decode($0, HelloAckPayload.self, ControlMessage.helloAck) },
        ControlMessageType.pairConfirm.rawValue: { decode($0, PairConfirmPayload.self, ControlMessage.pairConfirm) },
        ControlMessageType.pairResult.rawValue: { decode($0, PairResultPayload.self, ControlMessage.pairResult) },
        ControlMessageType.streamStart.rawValue: { decode($0, StreamStartPayload.self, ControlMessage.streamStart) },
        ControlMessageType.streamStarted.rawValue: { decode($0, StreamStartedPayload.self, ControlMessage.streamStarted) },
        ControlMessageType.streamStop.rawValue: { decode($0, EmptyPayload.self, ControlMessage.streamStop) },
        ControlMessageType.keyframeRequest.rawValue: { decode($0, EmptyPayload.self, ControlMessage.keyframeRequest) },
        ControlMessageType.receiverReport.rawValue: { decode($0, ReceiverReportPayload.self, ControlMessage.receiverReport) },
        ControlMessageType.streamReconfigure.rawValue: { decode($0, StreamReconfigurePayload.self, ControlMessage.streamReconfigure) },
        ControlMessageType.ping.rawValue: { decode($0, PingPayload.self, ControlMessage.ping) },
        ControlMessageType.pong.rawValue: { decode($0, PongPayload.self, ControlMessage.pong) },
        ControlMessageType.bye.rawValue: { decode($0, ByePayload.self, ControlMessage.bye) },
    ]

    static func decode(type: UInt8, payload: Data) -> Result<ControlMessage, ControlFrameError> {
        guard let decoder = decoders[type] else {
            return decodeUnknown(type: type, payload: payload)
        }
        return decoder(payload)
    }

    private static func decode<T: Decodable>(
        _ data: Data,
        _ payloadType: T.Type,
        _ wrap: (T) -> ControlMessage
    ) -> Result<ControlMessage, ControlFrameError> {
        guard let value = try? JSONDecoder().decode(payloadType, from: data) else {
            return .failure(.badPayload)
        }
        return .success(wrap(value))
    }

    /// Unknown message types have no known schema (`docs/protocol.md` §2.2
    /// forward compatibility), but the payload must still be valid JSON.
    private static func decodeUnknown(type: UInt8, payload: Data) -> Result<ControlMessage, ControlFrameError> {
        guard (try? JSONSerialization.jsonObject(with: payload)) != nil else {
            return .failure(.badPayload)
        }
        return .success(.unknown(type: type, payload: payload))
    }
}

/// Incrementally decodes a stream of `ControlMessage` frames from partial
/// TCP reads (`docs/protocol.md` §2.1). One `feed(_:)` call's chunk may
/// contain half a frame, several frames, or split the 4-byte length field
/// itself; state carries over to the next call.
public struct ControlFrameDecoder: Sendable {
    private static let lengthFieldSize = 4
    private static let maxDeclaredLength = 65536

    private var buffer = Data()

    public init() {}

    public mutating func feed(_ chunk: Data) -> [Result<ControlMessage, ControlFrameError>] {
        buffer.append(chunk)
        var results: [Result<ControlMessage, ControlFrameError>] = []
        // Every successful extraction removes at least lengthFieldSize
        // bytes from `buffer`, so at most `buffer.count` extractions can
        // ever be valid. Bounding the loop by that count means feed(_:)
        // always terminates, even if a future change to
        // extractNextFrame() broke the buffer-shrinking invariant, rather
        // than spinning forever re-decoding a buffer that never empties.
        var remainingIterations = buffer.count
        while remainingIterations > 0, let outcome = extractNextFrame() {
            results.append(outcome)
            remainingIterations -= 1
        }
        return results
    }

    /// Removes and decodes one frame from the front of `buffer`, or
    /// returns `nil` when there is not yet enough data to decide.
    private mutating func extractNextFrame() -> Result<ControlMessage, ControlFrameError>? {
        guard buffer.count >= Self.lengthFieldSize else { return nil }
        let length = Int(buffer.readUInt32BE(at: 0))

        if length == 0 {
            buffer.removeFirst(Self.lengthFieldSize)
            return .failure(.badLength)
        }
        if length > Self.maxDeclaredLength {
            buffer.removeFirst(Self.lengthFieldSize)
            return .failure(.oversize)
        }

        let frameByteCount = Self.lengthFieldSize + length
        guard buffer.count >= frameByteCount else { return nil }

        let base = buffer.startIndex
        let typeIndex = buffer.index(base, offsetBy: Self.lengthFieldSize)
        let type = buffer[typeIndex]
        let payloadStart = buffer.index(after: typeIndex)
        let frameEnd = buffer.index(base, offsetBy: frameByteCount)
        let payload = buffer.subdata(in: payloadStart..<frameEnd)

        buffer.removeSubrange(base..<frameEnd)
        return ControlMessageDecoding.decode(type: type, payload: payload)
    }
}
