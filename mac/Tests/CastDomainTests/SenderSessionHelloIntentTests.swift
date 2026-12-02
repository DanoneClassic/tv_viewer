import CastDomain
import Foundation
import Testing
import TestSupport

/// ADR-007: HELLO says whether the user picked the TV (the TV may come to the foreground) or an
/// automatic retry is knocking (it never does).
@Suite struct SenderSessionHelloIntentTests {
    @Test func aConnectTheUserAskedForSaysIntentUser() throws {
        var harness = pairedHarness()
        try harness.drive(to: "connecting")

        let effects = harness.send(.connectionEstablished)

        guard case .sendHello(let hello)? = effects.first else { Issue.record("no HELLO"); return }
        #expect(hello.intent == .user)
    }

    @Test func aRetryAttemptSaysIntentReconnect() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)

        let effects = harness.send(.connectionEstablished)

        guard case .sendHello(let hello)? = effects.first else { Issue.record("no HELLO"); return }
        #expect(hello.intent == .reconnect)
    }

    @Test func aHelloBuiltWithoutAnIntentIsTheUsers() {
        #expect(Fixture.hello.intent == .user)
    }
}
