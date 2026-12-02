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

    /// What the menu bar window shows: the connection and the settings.
    struct Models {
        let menu: MenuBarViewModel
        let settings: SettingsViewModel
        /// Puts the Mac display mode back on quit (T8.7).
        let displayMatch: DisplayModeMatcher
    }

    static func makeModels() -> Models {
        let settings = StreamSettings(store: UserDefaultsPreferencesStore())
        let displays = SystemDisplayList()
        // One object answers both "what size is the stream planned from" and "what is captured".
        let display = PreferredCaptureDisplay(settings: settings, displays: displays)
        let displayMatch = DisplayModeMatcher(modes: CGDisplayModes(), displayId: { display.displayIdToSwitch() })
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
            mirroring: MacMirroringFactory(display: display),
            // docs/protocol.md §5.2: lowLatency is the default profile until the user picks another.
            autoStart: StreamAutoStart(settings: settings, display: display, matcher: displayMatch),
            power: WorkspacePowerEvents(),
            network: PathMonitorEvents(),
            log: OSLogSessionLog(),
            activity: ProcessActivityAssertion(),
            displayMatch: displayMatch)
        let viewModel = MenuBarViewModel(browser: BonjourDeviceBrowser(), driver: driver)
        viewModel.start()
        if let target = LaunchOptions(arguments: ProcessInfo.processInfo.arguments).connectTarget {
            viewModel.connectManually(target)
        }
        Task { await tick(driver) }
        return Models(
            menu: viewModel,
            settings: SettingsViewModel(
                settings: settings, displays: displays, launchAtLogin: SMAppLaunchAtLogin(),
                streamSettingChanged: { driver.submit(.restartStreamRequested) }),
            displayMatch: displayMatch)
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
