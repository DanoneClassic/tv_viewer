import Foundation
import Testing
import TestSupport
import CastProtocol

/// ADR-007: HELLO `intent` on the wire, per specs/vectors/hello_intent.json.
@Suite struct HelloIntentVectorTests {
    static let vectors = try! GoldenVectors.load("hello_intent")

    private static func intent(of vector: GoldenCase) throws -> HelloIntent? {
        guard case .object(let fields) = vector.expected["decoded"]?["fields"] ?? .null,
              case .string(let raw)? = fields["intent"] else { return nil }
        return try #require(HelloIntent(rawValue: raw))
    }

    @Test(arguments: vectors)
    func theIntentIsDecodedAsTheVectorSays(_ vector: GoldenCase) throws {
        var decoder = ControlFrameDecoder()
        let message = try #require(decoder.feed(try vector.input.hexData("hex")).first).get()

        guard case .hello(let hello) = message else { Issue.record("not a HELLO"); return }
        #expect(hello.intent == (try Self.intent(of: vector)))
    }

    @Test(arguments: vectors)
    func aHelloWithThatIntentDecodesBackToTheVectorMessage(_ vector: GoldenCase) throws {
        let hello = HelloPayload(
            protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook",
            pairingToken: try Self.intent(of: vector) == nil ? nil : "tok-1", intent: try Self.intent(of: vector))
        var decoder = ControlFrameDecoder()
        let expected = try #require(decoder.feed(try vector.input.hexData("hex")).first).get()

        var roundTrip = ControlFrameDecoder()
        #expect(try #require(roundTrip.feed(ControlFrameCodec.encode(.hello(hello))).first).get() == expected)
    }

    @Test func theWireNamesAreUserAndReconnect() {
        #expect(HelloIntent.user.rawValue == "user")
        #expect(HelloIntent.reconnect.rawValue == "reconnect")
    }
}
