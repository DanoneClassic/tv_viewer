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
private let mediaPort = 47_801

/// The view model with the stream planner and a fake stream factory wired in, like the app.
@MainActor private struct Rig {
    let connector = FakeControlConnector()
    let factory = FakeMirroringFactory()
    let viewModel: MenuBarViewModel

    init() {
        let session = SenderSession(
            identity: SenderIdentity(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook"),
            trustStore: InMemoryTrustStore(), proofSigner: FakePairingProofSigner(), clock: FakeClock())
        let driver = SessionDriver(
            session: session, connector: connector, trustSaver: FakeTrustSaver(), mirroring: factory,
            autoStart: StreamAutoStart(profile: .lowLatency, display: FakeCaptureDisplay(Resolution(width: 1920, height: 1080))))
        viewModel = MenuBarViewModel(browser: FakeDeviceBrowser(), driver: driver)
        viewModel.start()
    }

    var connection: FakeControlConnection { connector.connections[0] }

    /// Connects; the planner starts the stream by itself, as it does after a handshake.
    func streaming() async {
        viewModel.connect(to: tv)
        await waitUntil { connector.connections.count == 1 }
        connection.push(.connectionEstablished)
        connection.push(.helloAckReceived(HelloAck(status: .ok, receiver: receiver, nonce: nil)))
        await waitUntil { viewModel.phase == .streaming(deviceName: tv.name) }
    }

    /// The TV also confirmed with STREAM_STARTED, so the Mac runs its media stream.
    func mediaRunning() async {
        await streaming()
        connection.push(.streamStartedReceived(mediaPort: mediaPort))
        await waitUntil { !factory.streams.isEmpty }
    }
}

@MainActor private func waitUntil(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<2_000 where !condition() {
        try? await Task.sleep(for: .milliseconds(1))
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct MenuBarViewModelStreamingTests {
    @Test func aRunningStreamIsShownAsStreaming() async {
        let rig = Rig()
        await rig.streaming()

        #expect(rig.viewModel.phase == .streaming(deviceName: "Living Room TV"))
    }

    /// The TV stopped the stream (STREAM_STOP): the Mac is connected but nothing is mirrored.
    @Test func aStreamStoppedByTheTvLeavesTheMacConnected() async {
        let rig = Rig()
        await rig.streaming()

        rig.connection.push(.streamStopReceived)
        await waitUntil { rig.viewModel.phase == .connected(deviceName: tv.name) }

        #expect(rig.viewModel.phase == .connected(deviceName: "Living Room TV"))
    }

    @Test func startMirroringAfterTheTvStoppedItStreamsAgain() async {
        let rig = Rig()
        await rig.streaming()
        rig.connection.push(.streamStopReceived)
        await waitUntil { rig.viewModel.phase == .connected(deviceName: tv.name) }

        rig.viewModel.startMirroring()
        await waitUntil { rig.viewModel.phase == .streaming(deviceName: tv.name) }

        #expect(rig.viewModel.phase == .streaming(deviceName: "Living Room TV"))
        #expect(rig.connection.sent.filter { if case .sendStreamStart = $0 { true } else { false } }.count == 2)
    }

    @Test func stoppingWhileStreamingDisconnectsAndSaysBye() async {
        let rig = Rig()
        await rig.streaming()

        rig.viewModel.disconnect()
        await waitUntil { rig.viewModel.phase == .idle }

        #expect(rig.viewModel.phase == .idle)
        #expect(rig.connection.sent.last == .sendBye(.user))
    }

    @Test func thereIsNoAudioNoticeUntilTheAudioFails() async {
        let rig = Rig()
        await rig.mediaRunning()

        #expect(!rig.viewModel.audioLost)
    }

    /// No sound is better than no picture, but the user should know why the TV is silent.
    @Test func aLostAudioPathShowsANoticeWhileTheStreamGoesOn() async {
        let rig = Rig()
        await rig.mediaRunning()

        rig.factory.streams[0].announce(.audioFailed)
        await waitUntil { rig.viewModel.audioLost }

        #expect(rig.viewModel.audioLost)
        #expect(rig.viewModel.phase == .streaming(deviceName: "Living Room TV"))
    }

    @Test func theAudioNoticeGoesWhenTheStreamStops() async {
        let rig = Rig()
        await rig.mediaRunning()
        rig.factory.streams[0].announce(.audioFailed)
        await waitUntil { rig.viewModel.audioLost }

        rig.connection.push(.streamStopReceived)
        await waitUntil { !rig.viewModel.audioLost }

        #expect(!rig.viewModel.audioLost)
    }
}
