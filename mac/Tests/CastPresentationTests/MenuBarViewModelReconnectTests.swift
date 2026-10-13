import CastDomain
import Foundation
import Testing
import TestSupport
@testable import CastPresentation

private let tv = TVDevice(
    id: "tv-1", name: "Living Room TV", model: nil,
    endpoint: .hostPort(host: "192.168.1.20", port: 47800),
    maxResolution: nil, videoCodecs: ["h264"], source: .discovered)
private let receiver = ReceiverInfo(
    deviceId: "tv-1", deviceName: "Living Room TV",
    display: DisplayMode(width: 1920, height: 1080, refreshHz: 60), videoCodecs: ["h264"], audioCodecs: ["pcm"])

/// The view model wired like the app, for a TV paired before, with a clock the test moves.
@MainActor private struct Rig {
    let clock = FakeClock()
    let browser = FakeDeviceBrowser()
    let connector = FakeControlConnector()
    let driver: SessionDriver
    let viewModel: MenuBarViewModel

    init() {
        let session = SenderSession(
            identity: SenderIdentity(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook"),
            trustStore: InMemoryTrustStore(tokens: [tv.id: "token-1"]), proofSigner: FakePairingProofSigner(), clock: clock)
        driver = SessionDriver(
            session: session, connector: connector, trustSaver: FakeTrustSaver(), mirroring: FakeMirroringFactory(),
            autoStart: StreamAutoStart(profile: .lowLatency, display: FakeCaptureDisplay(Resolution(width: 1920, height: 1080))))
        viewModel = MenuBarViewModel(browser: browser, driver: driver)
        viewModel.start()
    }

    func streaming() async {
        viewModel.connect(to: tv)
        await waitUntil { connector.connections.count == 1 }
        connector.connections[0].push(.connectionEstablished)
        connector.connections[0].push(.helloAckReceived(HelloAck(status: .ok, receiver: receiver, nonce: nil)))
        await waitUntil { viewModel.phase == .streaming(deviceName: tv.name) }
    }

    /// The stream was lost; the menu waits for the first retry.
    func lost() async {
        await streaming()
        connector.connections[0].push(.disconnected)
        await waitUntil { viewModel.phase == .reconnecting(deviceName: tv.name) }
    }
}

@MainActor private func waitUntil(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<2_000 where !condition() {
        try? await Task.sleep(for: .milliseconds(1))
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct MenuBarViewModelReconnectTests {
    @Test func aLostStreamShowsACalmReconnectingState() async {
        let rig = Rig()
        await rig.lost()

        #expect(rig.viewModel.phase == .reconnecting(deviceName: "Living Room TV"))
    }

    @Test func cancelEndsTheRetry() async {
        let rig = Rig()
        await rig.lost()

        rig.viewModel.disconnect()
        await waitUntil { rig.viewModel.phase == .idle }

        #expect(rig.viewModel.phase == .idle)
    }

    /// The first retry is due 0.5 s after the loss; the TV accepts it and the picture comes back.
    @Test func aSuccessfulRetryStreamsAgain() async {
        let rig = Rig()
        await rig.lost()

        rig.clock.set(ms: 500)
        rig.driver.submit(.tick)
        await waitUntil { rig.connector.connections.count == 2 }
        rig.connector.connections[1].push(.connectionEstablished)
        rig.connector.connections[1].push(.helloAckReceived(HelloAck(status: .ok, receiver: receiver, nonce: nil)))
        await waitUntil { rig.viewModel.phase == .streaming(deviceName: tv.name) }

        #expect(rig.viewModel.phase == .streaming(deviceName: "Living Room TV"))
    }

    /// After a network change the TVs may have new addresses: the list is browsed again from scratch.
    @Test func aNetworkChangeStartsDiscoveryOver() async {
        let rig = Rig()
        let moved = TVDevice(
            id: "tv-1", name: "Living Room TV", model: nil, endpoint: .service(name: "Living Room TV"),
            maxResolution: nil, videoCodecs: ["h264"], source: .discovered)
        let gone = TVDevice(
            id: "tv-7", name: "Old Network TV", model: nil, endpoint: .service(name: "Old Network TV"),
            maxResolution: nil, videoCodecs: ["h264"], source: .discovered)
        rig.browser.push(.found(gone))
        await waitUntil { rig.viewModel.devices == [gone] }

        rig.driver.submit(.networkChanged)
        await waitUntil { rig.browser.startCount == 2 }
        rig.browser.push(.found(moved))
        await waitUntil { rig.viewModel.devices == [moved] }

        #expect(rig.browser.stopCount == 1)
        #expect(rig.viewModel.devices == [moved])
    }

    /// The round trip belongs to the lost link: none while reconnecting, measured afresh after.
    @Test func theRoundTripIsForgottenWhileReconnecting() async {
        let rig = Rig()
        await rig.streaming()
        rig.clock.set(ms: 24)
        rig.connector.connections[0].push(.pongReceived(t: 0))
        await waitUntil { rig.viewModel.roundTripMs != nil }

        rig.connector.connections[0].push(.disconnected)
        await waitUntil { rig.viewModel.phase == .reconnecting(deviceName: tv.name) }

        #expect(rig.viewModel.roundTripMs == nil)
    }
}
