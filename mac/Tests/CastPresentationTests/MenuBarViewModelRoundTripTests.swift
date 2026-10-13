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

/// The view model with a planner wired in, so a handshake leads straight to streaming.
@MainActor private struct Rig {
    let connector = FakeControlConnector()
    let clock = FakeClock()
    let viewModel: MenuBarViewModel

    init(autoStart: Bool = true) {
        let session = SenderSession(
            identity: SenderIdentity(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook"),
            trustStore: InMemoryTrustStore(), proofSigner: FakePairingProofSigner(), clock: clock)
        let driver = SessionDriver(
            session: session, connector: connector, trustSaver: FakeTrustSaver(), mirroring: FakeMirroringFactory(),
            autoStart: autoStart
                ? StreamAutoStart(profile: .lowLatency, display: FakeCaptureDisplay(Resolution(width: 1920, height: 1080)))
                : nil)
        viewModel = MenuBarViewModel(browser: FakeDeviceBrowser(), driver: driver)
        viewModel.start()
    }

    var connection: FakeControlConnection { connector.connections[0] }

    func handshake(until phase: MenuPhase) async {
        viewModel.connect(to: tv)
        await waitUntil { connector.connections.count == 1 }
        connection.push(.connectionEstablished)
        connection.push(.helloAckReceived(HelloAck(status: .ok, receiver: receiver, nonce: nil)))
        await waitUntil { viewModel.phase == phase }
    }

    /// The TV answers a PING sent at 0 ms, `ms` after it.
    func pong(afterMs ms: Int64) async {
        clock.set(ms: ms)
        connection.push(.pongReceived(t: 0))
    }
}

@MainActor private func waitUntil(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<2_000 where !condition() {
        try? await Task.sleep(for: .milliseconds(1))
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct MenuBarViewModelRoundTripTests {
    @Test func hasNoRoundTripBeforeAnyPong() async {
        let rig = Rig()
        await rig.handshake(until: .streaming(deviceName: tv.name))

        #expect(rig.viewModel.roundTripMs == nil)
    }

    @Test func showsTheRoundTripWhileStreaming() async {
        let rig = Rig()
        await rig.handshake(until: .streaming(deviceName: tv.name))

        await rig.pong(afterMs: 24)
        await waitUntil { rig.viewModel.roundTripMs != nil }

        #expect(rig.viewModel.roundTripMs == 24)
    }

    @Test func showsNoRoundTripWhileOnlyConnected() async {
        let rig = Rig(autoStart: false)
        await rig.handshake(until: .connected(deviceName: tv.name))

        await rig.pong(afterMs: 24)
        rig.connection.push(.frameReceived)
        await waitUntil { rig.viewModel.phase == .connected(deviceName: tv.name) }
        try? await Task.sleep(for: .milliseconds(50))

        #expect(rig.viewModel.roundTripMs == nil)
    }

    @Test func forgetsTheRoundTripWhenTheStreamStops() async {
        let rig = Rig()
        await rig.handshake(until: .streaming(deviceName: tv.name))
        await rig.pong(afterMs: 24)
        await waitUntil { rig.viewModel.roundTripMs != nil }

        rig.connection.push(.streamStopReceived)
        await waitUntil { rig.viewModel.phase == .connected(deviceName: tv.name) }

        #expect(rig.viewModel.roundTripMs == nil)
    }

    @Test func startsFromScratchOnTheNextStream() async {
        let rig = Rig()
        await rig.handshake(until: .streaming(deviceName: tv.name))
        await rig.pong(afterMs: 24)
        await waitUntil { rig.viewModel.roundTripMs != nil }
        rig.connection.push(.streamStopReceived)
        await waitUntil { rig.viewModel.phase == .connected(deviceName: tv.name) }

        rig.viewModel.startMirroring()
        await waitUntil { rig.viewModel.phase == .streaming(deviceName: tv.name) }

        #expect(rig.viewModel.roundTripMs == nil)
    }
}
