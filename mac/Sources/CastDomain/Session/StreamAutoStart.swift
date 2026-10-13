import Foundation

/// "Pick a TV → the screen is on the TV": as soon as the handshake (HELLO_ACK ok, or a successful
/// pairing) leaves the session `ready`, the stream is requested, negotiated for that TV
/// (docs/protocol.md §5.2–5.3). A `ready` reached any other way (the TV sent STREAM_STOP) stays
/// without a stream. Sound (48 kHz stereo PCM, §3.3) is offered when the TV plays PCM.
public struct StreamAutoStart: Sendable {
    static let pcm = AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2)

    private let profile: StreamProfile
    private let display: any CaptureDisplay

    public init(profile: StreamProfile, display: any CaptureDisplay) {
        self.profile = profile
        self.display = display
    }

    /// The event to submit after the session went from `previous` to `state`, or nil. A stream
    /// that cannot be planned (no display, no common codec) is reported as `mirroringFailed`.
    public func event(from previous: SenderState, to state: SenderState) -> SenderEvent? {
        guard previous.isHandshaking, case .ready(let link) = state else { return nil }
        guard let video = negotiate(for: link.receiver) else { return .mirroringFailed }
        return .startRequested(StreamStart(video: video, audio: link.receiver.audioCodecs.contains(Self.pcm.codec) ? Self.pcm : nil))
    }

    private func negotiate(for receiver: ReceiverInfo) -> StreamConfig? {
        guard let mac = display.pixelSize() else { return nil }
        return try? StreamConfigNegotiator.negotiate(
            tvDisplay: Resolution(width: receiver.display.width, height: receiver.display.height),
            tvVideoCodecs: receiver.videoCodecs,
            macDisplay: mac,
            profile: profile)
    }
}

private extension SenderState {
    /// States that end in `ready` once the receiver accepts this Mac.
    var isHandshaking: Bool {
        switch self {
        case .handshaking, .pairing: return true
        default: return false
        }
    }
}
