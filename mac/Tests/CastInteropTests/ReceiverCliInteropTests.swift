import CastDomain
import CastInfrastructure
import CastProtocol
import Foundation
import Testing

/// The real Mac adapters against the real JVM receiver (`tv/receiver-cli`) over loopback.
/// Run through `make interop`, which starts the CLI and exports its port and fixed test PIN.
@Suite(.serialized, .timeLimit(.minutes(2))) struct ReceiverCliInteropTests {
    private let target: InteropTarget
    private let service = "dev.tvcast.tests.interop.\(UUID().uuidString)"
    private let deviceId = "mac-interop-\(UUID().uuidString)"

    init() throws {
        target = try InteropTarget.fromEnvironment()
    }

    private func newDriver() -> InteropDriver {
        InteropDriver(deviceId: deviceId, keychain: KeychainTrustStore(service: service))
    }

    private func cleanUp() {
        try? KeychainTrustStore(service: service).removeToken(forReceiver: target.tv.id)
    }

    /// Connects, enters the TV's PIN and waits until the session is ready.
    private func pair(_ driver: InteropDriver) async throws {
        await driver.connect(to: target.tv)
        #expect(await driver.wait { await $0.prompts.count == 1 })
        await driver.submit(pin: target.pin)
        #expect(await driver.wait { await $0.isReady })
    }

    @Test func pairsWithThePinTheTvShows() async throws {
        defer { cleanUp() }
        let driver = newDriver()

        try await pair(driver)

        #expect(KeychainTrustStore(service: service).pairingToken(forReceiver: target.tv.id) != nil)
        await driver.stop()
    }

    @Test func aWrongPinLeavesTwoAttempts() async throws {
        defer { cleanUp() }
        let driver = newDriver()
        await driver.connect(to: target.tv)
        #expect(await driver.wait { await $0.prompts.count == 1 })

        await driver.submit(pin: target.pin == "0000" ? "0001" : "0000")

        #expect(await driver.wait { await $0.prompts.count == 2 })
        #expect(await driver.prompts == [3, 2])
        await driver.stop()
    }

    @Test func reconnectsWithoutAPinAfterPairing() async throws {
        defer { cleanUp() }
        let first = newDriver()
        try await pair(first)
        await first.stop()
        #expect(await first.wait { await $0.channelEnded })

        let second = newDriver()
        await second.connect(to: target.tv)

        #expect(await second.wait { await $0.isReady })
        #expect(await second.prompts.isEmpty)
        await second.stop()
    }

    @Test func pingIsAnsweredWithPong() async throws {
        defer { cleanUp() }
        let driver = newDriver()
        try await pair(driver)

        await driver.tick(afterMs: 1_000)

        #expect(await driver.wait { await $0.received.contains(.pong(PongPayload(t: 2_000))) })
        await driver.stop()
    }

    @Test func byeEndsTheSessionCleanly() async throws {
        defer { cleanUp() }
        let driver = newDriver()
        try await pair(driver)

        await driver.stop()

        #expect(await driver.wait { await $0.channelEnded })
        #expect(await driver.state == .idle)
        #expect(await driver.failures.isEmpty)
    }
}

extension InteropDriver {
    var isReady: Bool {
        if case .ready = state { return true }
        return false
    }
}
