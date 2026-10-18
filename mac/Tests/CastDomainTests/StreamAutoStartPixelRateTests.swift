import CastDomain
import Foundation
import Testing
import TestSupport

private let retina = Resolution(width: 3024, height: 1964)

/// A link to a receiver whose deviceId differs from the local TV id (`Fixture.tv.id` is "tv-1").
private func link(receiverId: String = "tv-serial-9", display: DisplayMode = Fixture.receiver.display) throws -> LiveLink {
    var harness = SessionHarness()
    try harness.drive(to: "handshaking")
    let receiver = ReceiverInfo(
        deviceId: receiverId, deviceName: "TV", display: display, videoCodecs: ["h264"], audioCodecs: ["pcm"])
    harness.send(.helloAckReceived(HelloAck(status: .ok, receiver: receiver, nonce: nil)))
    guard case .ready(let link) = harness.session.state else { throw HarnessError.unknownState("ready") }
    return link
}

private func planner(
    _ rungs: [String: Int], profile: StreamProfile = .lowLatency, display: Resolution? = retina
) -> (StreamAutoStart, StreamSettings) {
    var preferences = StreamPreferences(profile: profile, audioEnabled: false, displayId: nil)
    preferences.pixelRateRungs = rungs
    let settings = StreamSettings(store: InMemoryPreferencesStore(preferences))
    return (StreamAutoStart(settings: settings, display: FakeCaptureDisplay(display)), settings)
}

private func video(_ width: Int, _ height: Int, fps: Int, bitrate: Int) -> StreamConfig {
    StreamConfig(codec: "h264", resolution: Resolution(width: width, height: height), fps: fps, bitrate: bitrate, maxBitrate: bitrate)
}

/// docs/protocol.md §5.1 "Pixel-rate adaptation": a TV that needed a lower rung starts its next
/// stream there, and an overload moves it one rung further down, never below the last one.
@Suite struct StreamAutoStartPixelRateTests {
    @Test(arguments: [
        ([String: Int](), video(1920, 1080, fps: 60, bitrate: 12_000_000)),
        (["tv-serial-9": 1], video(1920, 1080, fps: 30, bitrate: 6_000_000)),
        (["tv-serial-9": 2], video(1280, 720, fps: 30, bitrate: 2_666_666)),
        (["tv-serial-9": 7], video(1280, 720, fps: 30, bitrate: 2_666_666)),
        (["tv-1": 2], video(1920, 1080, fps: 60, bitrate: 12_000_000)),
    ])
    func aStreamStartsAtTheRungRememberedForThatReceiver(rungs: [String: Int], expected: StreamConfig) throws {
        let (sut, _) = planner(rungs)

        #expect(sut.event(for: try link()) == .startRequested(StreamStart(video: expected, audio: nil)))
    }

    @Test(arguments: [
        ([String: Int](), StreamProfile.lowLatency, true, 1),
        (["tv-serial-9": 1], .lowLatency, true, 2),
        (["tv-serial-9": 2], .lowLatency, false, 2),
        (["tv-serial-9": 1], .quality, false, 1),
    ])
    func anOverloadStepsTheReceiverOneRungDown(rungs: [String: Int], profile: StreamProfile, stepped: Bool, remembered: Int) throws {
        let (sut, settings) = planner(rungs, profile: profile)
        let link = try link(display: DisplayMode(width: 3840, height: 2160, refreshHz: 60))

        #expect(sut.stepDown(for: link) == stepped)
        #expect(settings.preferences.pixelRateRungs["tv-serial-9"] == remembered)
    }

    @Test func otherReceiversKeepTheirRungs() throws {
        let (sut, settings) = planner(["tv-other": 2])

        sut.stepDown(for: try link())

        #expect(settings.preferences.pixelRateRungs == ["tv-other": 2, "tv-serial-9": 1])
    }

    @Test func aStreamThatCannotBePlannedTakesNoStep() throws {
        let (sut, settings) = planner([:], display: nil)

        #expect(sut.stepDown(for: try link()) == false)
        #expect(settings.preferences.pixelRateRungs.isEmpty)
    }
}
