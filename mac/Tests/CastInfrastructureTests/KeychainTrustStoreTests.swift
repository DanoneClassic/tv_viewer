import CastDomain
import Foundation
import Testing
import CastInfrastructure

/// Runs `body` against a store under a service name no other test (or the real app) uses, then
/// deletes every item the test may have written, so the login keychain is left as it was.
private func withScratchStore(
    receivers: [String] = ["tv-a", "tv-b"],
    _ body: (KeychainTrustStore, String) throws -> Void
) throws {
    let service = "dev.tvcast.tests.\(UUID().uuidString)"
    let store = KeychainTrustStore(service: service)
    defer { receivers.forEach { try? store.removeToken(forReceiver: $0) } }
    try body(store, service)
}

@Suite(.serialized) struct KeychainTrustStoreTests {
    @Test func unknownReceiverHasNoToken() throws {
        try withScratchStore { store, _ in
            #expect(store.pairingToken(forReceiver: "tv-a") == nil)
        }
    }

    @Test(arguments: ["dG9rZW4tMQ==", "", "üñï©ødé token"])
    func savedTokenIsReadBackForTheSameReceiver(token: String) throws {
        try withScratchStore { store, _ in
            try store.save(pairingToken: token, forReceiver: "tv-a")

            #expect(store.pairingToken(forReceiver: "tv-a") == token)
            #expect(store.pairingToken(forReceiver: "tv-b") == nil)
        }
    }

    @Test func savingAgainReplacesTheToken() throws {
        try withScratchStore { store, _ in
            try store.save(pairingToken: "old", forReceiver: "tv-a")
            try store.save(pairingToken: "new", forReceiver: "tv-a")

            #expect(store.pairingToken(forReceiver: "tv-a") == "new")
        }
    }

    @Test func tokensAreKeptPerReceiver() throws {
        try withScratchStore { store, _ in
            try store.save(pairingToken: "token-a", forReceiver: "tv-a")
            try store.save(pairingToken: "token-b", forReceiver: "tv-b")

            #expect(store.pairingToken(forReceiver: "tv-a") == "token-a")
            #expect(store.pairingToken(forReceiver: "tv-b") == "token-b")
        }
    }

    @Test func removedTokenIsGoneAndOthersStay() throws {
        try withScratchStore { store, _ in
            try store.save(pairingToken: "token-a", forReceiver: "tv-a")
            try store.save(pairingToken: "token-b", forReceiver: "tv-b")

            try store.removeToken(forReceiver: "tv-a")

            #expect(store.pairingToken(forReceiver: "tv-a") == nil)
            #expect(store.pairingToken(forReceiver: "tv-b") == "token-b")
        }
    }

    @Test func removingAnUnknownReceiverIsNotAnError() throws {
        try withScratchStore { store, _ in
            try store.removeToken(forReceiver: "tv-a")
        }
    }

    @Test func storesWithDifferentServiceNamesDoNotSeeEachOther() throws {
        try withScratchStore { store, _ in
            try withScratchStore { other, _ in
                try store.save(pairingToken: "mine", forReceiver: "tv-a")

                #expect(other.pairingToken(forReceiver: "tv-a") == nil)
            }
        }
    }

    @Test func aSecondInstanceWithTheSameServiceReadsTheSavedToken() throws {
        try withScratchStore { store, service in
            try store.save(pairingToken: "persisted", forReceiver: "tv-a")

            #expect(KeychainTrustStore(service: service).pairingToken(forReceiver: "tv-a") == "persisted")
        }
    }

    @Test func servesAsTheDomainTrustStore() throws {
        try withScratchStore { store, _ in
            try store.save(pairingToken: "via-port", forReceiver: "tv-a")
            let port: any TrustStore = store

            #expect(port.pairingToken(forReceiver: "tv-a") == "via-port")
        }
    }
}
