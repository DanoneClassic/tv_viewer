import CastDomain
import Foundation
import Observation

/// What the menu shows about the connection, derived from the session state and nothing else.
public enum MenuPhase: Sendable, Equatable {
    case idle
    case connecting(deviceName: String)
    /// The TV shows a PIN. `isChecking` is true while the TV verifies the PIN just sent.
    case pairing(deviceName: String, attemptsLeft: Int, isChecking: Bool)
    case connected(deviceName: String)
    case failed(SessionFailure)

    init(state: SenderState) {
        switch state {
        case .idle: self = .idle
        case .connecting(let tv), .handshaking(let tv, _): self = .connecting(deviceName: tv.name)
        case .awaitingPin(let pending): self = .pairing(deviceName: pending.tv.name, attemptsLeft: pending.attemptsLeft, isChecking: false)
        case .pairing(let pending): self = .pairing(deviceName: pending.tv.name, attemptsLeft: pending.attemptsLeft, isChecking: true)
        case .ready(let link), .streaming(let link, _): self = .connected(deviceName: link.tv.name)
        case .failed(let failure): self = .failed(failure)
        }
    }
}

extension SessionFailure {
    /// The localization key of the message the user sees for this failure.
    public var messageKey: String {
        switch self {
        case .connection: return "failure.connection"
        case .timeout: return "failure.timeout"
        case .versionMismatch: return "failure.versionMismatch"
        case .pairingFailed: return "failure.pairingFailed"
        case .protocolError: return "failure.protocolError"
        case .busy: return "failure.busy"
        case .mirroring: return "failure.mirroring"
        }
    }
}

/// The menu bar popover's state and actions: the TV list (discovered plus typed in), the connection
/// phase and the PIN prompt. Views only render it and forward taps.
@MainActor @Observable
public final class MenuBarViewModel {
    public private(set) var devices: [TVDevice] = []
    public private(set) var phase: MenuPhase = .idle
    /// The last PIN sent was not 4 digits; the prompt stays open.
    public private(set) var pinWasRejected = false
    public private(set) var manualEntryError: ManualEntryError?

    private var directory = DeviceDirectory()
    private let browser: any DeviceBrowser
    private let driver: SessionDriver
    private var tasks: [Task<Void, Never>] = []

    public init(browser: any DeviceBrowser, driver: SessionDriver) {
        self.browser = browser
        self.driver = driver
    }

    /// Starts discovery and follows the session; call once.
    public func start() {
        let browsing = browser.start()
        let updates = driver.updates
        tasks = [
            Task { [weak self] in
                for await event in browsing where !Task.isCancelled { self?.apply(event) }
            },
            // A stream hands out what it already buffered even after cancellation, so check here.
            Task { [weak self] in
                for await update in updates where !Task.isCancelled { self?.apply(update) }
            },
        ]
    }

    public func stop() {
        browser.stop()
        tasks.forEach { $0.cancel() }
        tasks = []
    }

    public func connect(to device: TVDevice) {
        driver.submit(.connectRequested(device))
    }

    public func connectManually(_ text: String) {
        switch ManualEntry.parse(text) {
        case .success(let device):
            manualEntryError = nil
            directory.removeManual(id: device.id)
            directory.addManual(device)
            devices = directory.devices
            connect(to: device)
        case .failure(let error):
            manualEntryError = error
        }
    }

    public func submitPin(_ pin: String) {
        driver.submit(.pinSubmitted(pin))
    }

    public func disconnect() {
        driver.submit(.stopRequested)
    }

    /// A failure stays on screen until the user dismisses it; the session treats stop as "dismiss".
    public func dismissFailure() {
        driver.submit(.stopRequested)
    }

    private func apply(_ event: BrowseEvent) {
        directory.apply(event)
        devices = directory.devices
    }

    private func apply(_ update: SessionUpdate) {
        phase = MenuPhase(state: update.state)
        if update.effects.contains(.rejectMalformedPin) {
            pinWasRejected = true
        } else if update.event.startsPinAttempt {
            pinWasRejected = false
        }
    }
}

private extension SenderEvent {
    /// Events after which an earlier "bad PIN" message no longer applies.
    var startsPinAttempt: Bool {
        switch self {
        case .pinSubmitted, .connectRequested: return true
        default: return false
        }
    }
}
