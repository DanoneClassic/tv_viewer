import CastDomain
import Foundation
import Observation

/// What the menu shows about the connection, derived from the session state and nothing else.
public enum MenuPhase: Sendable, Equatable {
    case idle
    case connecting(deviceName: String)
    /// The TV shows a PIN. `isChecking` is true while the TV verifies the PIN just sent.
    case pairing(deviceName: String, attemptsLeft: Int, isChecking: Bool)
    /// Connected, but nothing is mirrored: the TV stopped the stream, or it has not started yet.
    case connected(deviceName: String)
    /// The screen is being sent to the TV.
    case streaming(deviceName: String)
    /// The connection was lost; it is being tried again.
    case reconnecting(deviceName: String)
    case failed(SessionFailure)

    init(state: SenderState) {
        switch state {
        case .idle: self = .idle
        case .connecting(let tv), .handshaking(let tv, _): self = .connecting(deviceName: tv.name)
        case .awaitingPin(let pending): self = .pairing(deviceName: pending.tv.name, attemptsLeft: pending.attemptsLeft, isChecking: false)
        case .pairing(let pending): self = .pairing(deviceName: pending.tv.name, attemptsLeft: pending.attemptsLeft, isChecking: true)
        case .ready(let link): self = .connected(deviceName: link.tv.name)
        case .streaming(let link, _): self = .streaming(deviceName: link.tv.name)
        case .reconnecting(let retry): self = .reconnecting(deviceName: retry.tv.name)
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
        case .tvAppNotOpen: return "failure.tvAppNotOpen"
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
    /// The sound stopped while the picture goes on; shown as a calm note until the stream ends.
    public private(set) var audioLost = false
    /// Smoothed round trip to the TV in ms (docs/protocol.md §4.10); only while streaming.
    public private(set) var roundTripMs: Int?
    /// "Add TV…" was tapped: the address field is open.
    public private(set) var isAddingTV = false

    private var directory = DeviceDirectory()
    private let browser: any DeviceBrowser
    private let driver: SessionDriver
    private var following: Task<Void, Never>?
    private var browsing: Task<Void, Never>?

    public init(browser: any DeviceBrowser, driver: SessionDriver) {
        self.browser = browser
        self.driver = driver
    }

    /// Starts discovery and follows the session; call once.
    public func start() {
        let updates = driver.updates
        browse()
        // A stream hands out what it already buffered even after cancellation, so check here.
        following = Task { [weak self] in
            for await update in updates where !Task.isCancelled { self?.apply(update) }
        }
    }

    public func stop() {
        browser.stop()
        browsing?.cancel()
        following?.cancel()
        browsing = nil
        following = nil
    }

    private func browse() {
        let events = browser.start()
        browsing = Task { [weak self] in
            for await event in events where !Task.isCancelled { self?.apply(event) }
        }
    }

    /// The TVs found on the old network may be gone or have moved: browse again from scratch.
    private func restartDiscovery() {
        browser.stop()
        browsing?.cancel()
        apply(.reset)
        browse()
    }

    public func connect(to device: TVDevice) {
        driver.submit(.connectRequested(device))
    }

    public func beginAddingTV() {
        isAddingTV = true
    }

    public func cancelAddingTV() {
        isAddingTV = false
        manualEntryError = nil
    }

    public func connectManually(_ text: String) {
        switch ManualEntry.parse(text) {
        case .success(let device):
            manualEntryError = nil
            isAddingTV = false
            directory.removeManual(id: device.id)
            directory.addManual(device)
            devices = directory.devices
            connect(to: device)
        case .failure(let error):
            manualEntryError = error
        }
    }

    /// Asks for a stream on the connected TV, planned with the current settings.
    public func startMirroring() {
        driver.submit(.startMirroringRequested)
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
        if update.effects.contains(.restartDiscovery) { restartDiscovery() }
        phase = MenuPhase(state: update.state)
        audioLost = phase.isStreaming && (audioLost || update.effects.contains(.reportAudioFailure))
        roundTripMs = phase.isStreaming ? (update.effects.roundTripMs ?? roundTripMs) : nil
        if update.effects.contains(.rejectMalformedPin) {
            pinWasRejected = true
        } else if update.event.startsPinAttempt {
            pinWasRejected = false
        }
    }
}

private extension MenuPhase {
    var isStreaming: Bool {
        if case .streaming = self { return true }
        return false
    }
}

private extension [SenderEffect] {
    /// The round trip the session reported with this update, if any.
    var roundTripMs: Int? {
        for case .reportRoundTrip(let milliseconds) in self { return milliseconds }
        return nil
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
