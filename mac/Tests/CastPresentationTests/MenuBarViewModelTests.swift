import CastDomain
import Foundation
import Testing
import TestSupport
@testable import CastPresentation

private let tv = TVDevice(
    id: "tv-1",
    name: "Living Room TV",
    model: nil,
    endpoint: .hostPort(host: "192.168.1.20", port: 47800),
    maxResolution: nil,
    videoCodecs: ["h264"],
    source: .discovered
)
private let receiver = ReceiverInfo(
    deviceId: "tv-1",
    deviceName: "Living Room TV",
    display: DisplayMode(width: 1920, height: 1080, refreshHz: 60),
    videoCodecs: ["h264"],
    audioCodecs: ["pcm"]
)
private let nonce = Data(repeating: 7, count: 16)

/// The view model wired to a fake browser and fake connection, started.
@MainActor private struct Rig {
    let browser = FakeDeviceBrowser()
    let connector = FakeControlConnector()
    let viewModel: MenuBarViewModel

    init() {
        let session = SenderSession(
            identity: SenderIdentity(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook"),
            trustStore: InMemoryTrustStore(),
            proofSigner: FakePairingProofSigner(),
            clock: FakeClock()
        )
        let driver = SessionDriver(session: session, connector: connector, trustSaver: FakeTrustSaver())
        viewModel = MenuBarViewModel(browser: browser, driver: driver)
        viewModel.start()
    }

    var connection: FakeControlConnection { connector.connections[0] }

    /// Connects to `tv` and walks the handshake up to the PIN prompt.
    func pairingRequired() async {
        viewModel.connect(to: tv)
        await waitUntil { connector.connections.count == 1 }
        connection.push(.connectionEstablished)
        connection.push(.helloAckReceived(HelloAck(status: .pairingRequired, receiver: receiver, nonce: nonce)))
        await waitUntil { viewModel.phase == .pairing(deviceName: tv.name, attemptsLeft: 3, isChecking: false) }
    }

    func connected() async {
        viewModel.connect(to: tv)
        await waitUntil { connector.connections.count == 1 }
        connection.push(.connectionEstablished)
        connection.push(.helloAckReceived(HelloAck(status: .ok, receiver: receiver, nonce: nil)))
        await waitUntil { viewModel.phase == .connected(deviceName: tv.name) }
    }
}

/// Polls the main actor until `condition` holds; a test that never gets there fails on its own
/// expectation afterwards, so this only bounds the wait.
@MainActor private func waitUntil(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<2_000 where !condition() {
        try? await Task.sleep(for: .milliseconds(1))
    }
}

@MainActor @Suite struct MenuBarViewModelTests {
    @Test func discoveredTvsAppearAndDisappear() async {
        let rig = Rig()
        rig.browser.push(.found(tv))
        await waitUntil { rig.viewModel.devices == [tv] }
        #expect(rig.viewModel.devices == [tv])

        rig.browser.push(.lost(id: "tv-1"))
        await waitUntil { rig.viewModel.devices.isEmpty }
        #expect(rig.viewModel.devices.isEmpty)
    }

    @Test func startsIdle() {
        #expect(Rig().viewModel.phase == .idle)
    }

    @Test func connectingToATvShowsItsName() async {
        let rig = Rig()
        rig.viewModel.connect(to: tv)
        await waitUntil { rig.viewModel.phase != .idle }
        #expect(rig.viewModel.phase == .connecting(deviceName: "Living Room TV"))
        #expect(rig.connector.endpoints == [tv.endpoint])
    }

    @Test func pairingTvAsksForThePinWithAllAttempts() async {
        let rig = Rig()
        await rig.pairingRequired()
        #expect(rig.viewModel.phase == .pairing(deviceName: "Living Room TV", attemptsLeft: 3, isChecking: false))
    }

    @Test func submittedPinIsBeingChecked() async {
        let rig = Rig()
        await rig.pairingRequired()
        rig.viewModel.submitPin("4821")
        await waitUntil { rig.viewModel.phase == .pairing(deviceName: tv.name, attemptsLeft: 3, isChecking: true) }
        #expect(rig.viewModel.phase == .pairing(deviceName: "Living Room TV", attemptsLeft: 3, isChecking: true))
    }

    @Test func wrongPinShowsTheAttemptsLeft() async {
        let rig = Rig()
        await rig.pairingRequired()
        rig.viewModel.submitPin("4821")
        rig.connection.push(.pairResultReceived(PairResult(ok: false, pairingToken: nil, attemptsLeft: 2)))
        await waitUntil { rig.viewModel.phase == .pairing(deviceName: tv.name, attemptsLeft: 2, isChecking: false) }
        #expect(rig.viewModel.phase == .pairing(deviceName: "Living Room TV", attemptsLeft: 2, isChecking: false))
    }

    @Test(arguments: ["", "123", "12345", "12a4"])
    func malformedPinIsRejectedWithoutLeavingThePrompt(pin: String) async {
        let rig = Rig()
        await rig.pairingRequired()
        rig.viewModel.submitPin(pin)
        await waitUntil { rig.viewModel.pinWasRejected }
        #expect(rig.viewModel.pinWasRejected)
        #expect(rig.viewModel.phase == .pairing(deviceName: "Living Room TV", attemptsLeft: 3, isChecking: false))
    }

    @Test func rejectionClearsWhenAWellFormedPinFollows() async {
        let rig = Rig()
        await rig.pairingRequired()
        rig.viewModel.submitPin("12")
        await waitUntil { rig.viewModel.pinWasRejected }
        rig.viewModel.submitPin("4821")
        await waitUntil { !rig.viewModel.pinWasRejected }
        #expect(!rig.viewModel.pinWasRejected)
    }

    @Test func acceptedPinConnects() async {
        let rig = Rig()
        await rig.pairingRequired()
        rig.viewModel.submitPin("4821")
        rig.connection.push(.pairResultReceived(PairResult(ok: true, pairingToken: "t", attemptsLeft: 3)))
        await waitUntil { rig.viewModel.phase == .connected(deviceName: tv.name) }
        #expect(rig.viewModel.phase == .connected(deviceName: "Living Room TV"))
    }

    @Test func disconnectReturnsToIdleAndSaysBye() async {
        let rig = Rig()
        await rig.connected()
        rig.viewModel.disconnect()
        await waitUntil { rig.viewModel.phase == .idle }
        #expect(rig.viewModel.phase == .idle)
        #expect(rig.connection.sent.last == .sendBye(.user))
    }

    @Test func lostConnectionShowsAFailureUntilDismissed() async {
        let rig = Rig()
        await rig.connected()
        rig.connection.push(.disconnected)
        await waitUntil { rig.viewModel.phase == .failed(.connection) }
        #expect(rig.viewModel.phase == .failed(.connection))

        rig.viewModel.dismissFailure()
        await waitUntil { rig.viewModel.phase == .idle }
        #expect(rig.viewModel.phase == .idle)
    }

    @Test(arguments: [
        ("192.168.1.5", "192.168.1.5", UInt16(47800)),
        (" tv.local:5000 ", "tv.local", UInt16(5000)),
    ])
    func manualAddressIsListedAndConnected(text: String, host: String, port: UInt16) async {
        let rig = Rig()
        rig.viewModel.connectManually(text)
        await waitUntil { rig.viewModel.phase != .idle }
        #expect(rig.viewModel.phase == .connecting(deviceName: host))
        #expect(rig.connector.endpoints == [.hostPort(host: host, port: port)])
        #expect(rig.viewModel.devices.map(\.name) == [host])
        #expect(rig.viewModel.manualEntryError == nil)
    }

    @Test(arguments: [("", ManualEntryError.empty), ("tv:0", .badPort), ("tv:abc", .badPort)])
    func badManualAddressIsReportedAndNotConnected(text: String, error: ManualEntryError) async {
        let rig = Rig()
        rig.viewModel.connectManually(text)
        #expect(rig.viewModel.manualEntryError == error)
        #expect(rig.viewModel.phase == .idle)
        #expect(rig.connector.endpoints.isEmpty)
    }

    @Test func manualErrorClearsOnTheNextValidAddress() async {
        let rig = Rig()
        rig.viewModel.connectManually("")
        rig.viewModel.connectManually("tv.local")
        #expect(rig.viewModel.manualEntryError == nil)
    }

    @Test func sameManualAddressIsListedOnce() async {
        let rig = Rig()
        rig.viewModel.connectManually("tv.local")
        rig.viewModel.connectManually("tv.local")
        #expect(rig.viewModel.devices.count == 1)
    }

    @Test func stoppedViewModelNoLongerFollowsTheSession() async {
        let rig = Rig()
        rig.viewModel.stop()
        rig.viewModel.connect(to: tv)
        await waitUntil { !rig.connector.endpoints.isEmpty }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.viewModel.phase == .idle)
    }

    @Test func stopEndsDiscovery() async {
        let rig = Rig()
        rig.viewModel.stop()
        #expect(rig.browser.stopCount == 1)
    }
}

@Suite struct FailureMessageKeyTests {
    @Test(arguments: [
        (SessionFailure.connection, "failure.connection"),
        (.timeout, "failure.timeout"),
        (.versionMismatch, "failure.versionMismatch"),
        (.pairingFailed, "failure.pairingFailed"),
        (.protocolError, "failure.protocolError"),
        (.busy, "failure.busy"),
        (.mirroring, "failure.mirroring"),
        (.tvAppNotOpen, "failure.tvAppNotOpen"),
    ])
    func everyFailureHasItsOwnMessageKey(failure: SessionFailure, key: String) {
        #expect(failure.messageKey == key)
    }
}
