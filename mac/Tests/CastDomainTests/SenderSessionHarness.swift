import CastDomain
import Foundation
import TestSupport

/// Shared values for the sender session tests; they stand in for one Mac talking to one TV.
enum Fixture {
    static let tv = TVDevice(
        id: "tv-1",
        name: "Living Room TV",
        model: nil,
        endpoint: .hostPort(host: "192.168.1.20", port: 47800),
        maxResolution: nil,
        videoCodecs: ["h264"],
        source: .discovered
    )
    static let identity = SenderIdentity(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook")
    static let receiver = ReceiverInfo(
        deviceId: "tv-1",
        deviceName: "Living Room TV",
        display: DisplayMode(width: 1920, height: 1080, refreshHz: 60),
        videoCodecs: ["h264"],
        audioCodecs: ["pcm"]
    )
    static let nonce = Data(repeating: 7, count: 16)
    static let pin = "4821"
    static let token = "token-1"
    static let video = StreamConfig(
        codec: "h264", resolution: Resolution(width: 1920, height: 1080), fps: 60, bitrate: 12_000_000, maxBitrate: 12_000_000
    )
    static let config = StreamStart(video: video, audio: AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2))

    static func ack(_ status: HelloAckStatus, nonce: Data? = nil) -> HelloAck {
        HelloAck(status: status, receiver: receiver, nonce: nonce)
    }

    static var hello: HelloRequest {
        HelloRequest(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook", pairingToken: nil)
    }

    static var proof: String {
        FakePairingProofSigner().proof(pin: pin, nonce: nonce, senderDeviceId: identity.deviceId)
    }

    static func wrongPinResult(attemptsLeft: Int) -> PairResult {
        PairResult(ok: false, pairingToken: nil, attemptsLeft: attemptsLeft)
    }
}

enum HarnessError: Error {
    case unknownState(String)
}

/// One sender session wired to fakes, plus the event paths that reach each named state.
struct SessionHarness {
    let clock = FakeClock()
    let trustStore: InMemoryTrustStore
    var session: SenderSession

    init(trustStore: InMemoryTrustStore = InMemoryTrustStore()) {
        self.trustStore = trustStore
        session = SenderSession(
            identity: Fixture.identity,
            trustStore: trustStore,
            proofSigner: FakePairingProofSigner(),
            clock: clock
        )
    }

    @discardableResult
    mutating func send(_ event: SenderEvent) -> [SenderEffect] {
        session.handle(event)
    }

    mutating func drive(to stateName: String) throws {
        guard let path = Self.paths[stateName] else { throw HarnessError.unknownState(stateName) }
        path.forEach { send($0) }
    }

    var label: String { stateLabel(session.state) }

    private static let toHandshaking: [SenderEvent] = [.connectRequested(Fixture.tv), .connectionEstablished]
    private static let toAwaitingPin = toHandshaking + [.helloAckReceived(Fixture.ack(.pairingRequired, nonce: Fixture.nonce))]
    private static let toReady = toHandshaking + [.helloAckReceived(Fixture.ack(.ok))]

    private static let paths: [String: [SenderEvent]] = [
        "idle": [],
        "connecting": [.connectRequested(Fixture.tv)],
        "handshaking": toHandshaking,
        "awaitingPin": toAwaitingPin,
        "pairing": toAwaitingPin + [.pinSubmitted(Fixture.pin)],
        "ready": toReady,
        "streaming": toReady + [.startRequested(Fixture.config)],
    ]
}

/// The state names used in specs/features/session/sender_session.feature.
func stateLabel(_ state: SenderState) -> String {
    switch state {
    case .idle: return "idle"
    case .connecting: return "connecting"
    case .handshaking: return "handshaking"
    case .awaitingPin: return "awaitingPin"
    case .pairing: return "pairing"
    case .ready: return "ready"
    case .streaming: return "streaming"
    case .reconnecting: return "reconnecting"
    case .failed(let failure): return "failed(\(failureLabel(failure)))"
    }
}

private func failureLabel(_ failure: SessionFailure) -> String {
    switch failure {
    case .connection: return "connection"
    case .timeout: return "timeout"
    case .versionMismatch: return "version_mismatch"
    case .pairingFailed: return "pairing_failed"
    case .protocolError: return "protocol_error"
    case .busy: return "busy"
    case .mirroring: return "mirroring"
    case .tvAppNotOpen: return "tv_app_not_open"
    }
}
