import Foundation
import Testing
import TestSupport
@testable import CastProtocol

/// Decodes every non-streaming `cases` row from `control_frames.json`
/// through a fresh `ControlFrameDecoder` fed the whole frame in one chunk,
/// and checks the parsed field values against the vector (not raw bytes),
/// per specs/README.md.
@Suite struct ControlFrameCodecTests {
    static let vectors = try! GoldenVectors.load("control_frames")
    static let decodableCases = vectors.filter { $0.expected["decoded"] != nil }

    @Test(arguments: decodableCases)
    func decodesKnownAndUnknownMessagesPerVector(_ vector: GoldenCase) throws {
        var decoder = ControlFrameDecoder()
        let results = decoder.feed(try vector.input.hexData("hex"))

        let message = try #require(results.first).get()
        let expected = vector.expected["decoded"]!

        #expect(message.wireName == (try expected.string("type")))
        #expect(Int(message.typeCode) == (try expected.int("typeCode")))
        // A `null`-valued optional field and an omitted key decode to the
        // same Swift `nil`, so both sides are normalized the same way
        // before comparing (our encoder omits nil optionals rather than
        // emitting an explicit `null`).
        let actualFields = droppingNullFields(try fieldsJSON(of: message))
        let expectedFields = droppingNullFields(expected["fields"] ?? .object([:]))
        #expect(actualFields == expectedFields)
    }

    @Test(arguments: decodableCases)
    func encodingAMessageRoundTripsBackToTheSameFields(_ vector: GoldenCase) throws {
        var decoder = ControlFrameDecoder()
        let original = try #require(decoder.feed(try vector.input.hexData("hex")).first).get()

        let reEncoded = ControlFrameCodec.encode(original)
        var roundTripDecoder = ControlFrameDecoder()
        let roundTripped = try #require(roundTripDecoder.feed(reEncoded).first).get()

        #expect(roundTripped == original)
    }

    @Test
    func helloMissingRequiredDeviceIdIsBadPayload() throws {
        let vector = try #require(Self.vectors.first { $0.name.contains("missing required deviceId") })

        var decoder = ControlFrameDecoder()
        let result = decoder.feed(try vector.input.hexData("hex"))

        #expect(result == [.failure(.badPayload)])
    }

    @Test
    func nonJSONPayloadIsBadPayload() throws {
        let vector = try #require(Self.vectors.first { $0.name.contains("non-JSON payload") })

        var decoder = ControlFrameDecoder()
        let result = decoder.feed(try vector.input.hexData("hex"))

        #expect(result == [.failure(.badPayload)])
    }

    /// Reconstructs the JSON payload of a decoded `ControlMessage` (by
    /// re-encoding it) and converts it to a `JSONValue` tree, so it can be
    /// compared against a vector's `expected.fields` by parsed value, as
    /// specs/README.md requires.
    /// Strips `null`-valued keys from a `JSONValue` object tree so it can
    /// be compared while treating an omitted optional key and an explicit
    /// `null` as equivalent.
    private func droppingNullFields(_ value: JSONValue) -> JSONValue {
        guard case .object(let fields) = value else { return value }
        let nonNull = fields.filter { $0.value != .null }
        return .object(nonNull.mapValues(droppingNullFields))
    }

    private func fieldsJSON(of message: ControlMessage) throws -> JSONValue {
        let frame = ControlFrameCodec.encode(message)
        let payload = frame.dropFirst(5)
        let object = try JSONSerialization.jsonObject(with: payload)
        return JSONValue(foundationObject: object)
    }
}

extension JSONValue {
    /// Converts a `JSONSerialization` result tree into a `JSONValue` tree.
    ///
    /// `NSNumber` bridges loosely to `Bool` in Swift (an `NSNumber` holding
    /// `1` can be cast `as? Bool`), so the boolean and numeric cases are
    /// told apart by the `NSNumber`'s own `CFBoolean` type id, not by
    /// pattern-matching `as Bool` first.
    init(foundationObject object: Any) {
        switch object {
        case let dict as [String: Any]:
            self = .object(dict.mapValues { JSONValue(foundationObject: $0) })
        case let array as [Any]:
            self = .array(array.map { JSONValue(foundationObject: $0) })
        case let string as String:
            self = .string(string)
        case is NSNull:
            self = .null
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else {
                self = .number(number.doubleValue)
            }
        default:
            self = .null
        }
    }
}
