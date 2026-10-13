import CastDomain
import CastInfrastructure
import CastPresentation
import CastProtocol
import Foundation

/// The composition root: the only place where concrete adapters meet the domain.
@MainActor
enum Composition {
    /// Session timers (handshake timeout, PING, heartbeat) are driven by this tick.
    private static let tickInterval = Duration.milliseconds(500)

    static func makeViewModel() -> MenuBarViewModel {
        let keychain = KeychainTrustStore()
        let session = SenderSession(
            identity: SenderIdentity(
                protocolVersion: ProtocolVersion.current,
                deviceId: SenderDeviceId.stored(in: .standard),
                deviceName: Host.current().localizedName ?? "Mac"
            ),
            trustStore: keychain,
            proofSigner: HMACPairingProofSigner(),
            clock: SystemClock()
        )
        let driver = SessionDriver(
            session: session,
            connector: NWControlConnector(),
            trustSaver: keychain,
            mirroring: MacMirroringFactory(),
            // docs/protocol.md §5.2: lowLatency is the default profile; there is no profile picker yet.
            autoStart: StreamAutoStart(profile: .lowLatency, display: MainCaptureDisplay()))
        let viewModel = MenuBarViewModel(browser: BonjourDeviceBrowser(), driver: driver)
        viewModel.start()
        Task { await tick(driver) }
        return viewModel
    }

    private static func tick(_ driver: SessionDriver) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: tickInterval)
            driver.submit(.tick)
        }
    }
}

/// This Mac's id in every HELLO (docs/protocol.md §2.2): random, made once, then kept.
enum SenderDeviceId {
    private static let key = "senderDeviceId"

    static func stored(in defaults: UserDefaults) -> String {
        if let existing = defaults.string(forKey: key) { return existing }
        let created = UUID().uuidString
        defaults.set(created, forKey: key)
        return created
    }
}
