import CastDomain
import Foundation
import Testing
import CastInfrastructure

@Suite(.serialized) struct KeychainTrustSaverTests {
    @Test func theKeychainStoreIsTheSessionsTrustSaver() throws {
        let store = KeychainTrustStore(service: "dev.tvcast.tests.\(UUID().uuidString)")
        defer { try? store.removeToken(forReceiver: "tv-a") }
        let saver: any TrustSaver = store

        try saver.save(pairingToken: "token-1", forReceiver: "tv-a")

        #expect(store.pairingToken(forReceiver: "tv-a") == "token-1")
    }
}
