import Foundation

/// "Pick a TV → the screen is on the TV": as soon as the handshake (HELLO_ACK ok, or a successful
/// pairing) leaves the session `ready`, the stream is requested, negotiated for that TV
/// (docs/protocol.md §5.2–5.3). A `ready` reached any other way (the TV sent STREAM_STOP) stays
/// without a stream. Sound (48 kHz stereo PCM, §3.3) is offered when the TV plays PCM and the user left it on.
public struct StreamAutoStart: Sendable {
    static let pcm = AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2)

    private let settings: StreamSettings
    private let display: any CaptureDisplay
    private let matcher: DisplayModeMatcher?

    /// Plans every stream from the settings as they are at that moment. With `matcher` and Match TV
    /// on, the display is first switched to the TV's aspect ratio (T8.7).
    public init(settings: StreamSettings, display: any CaptureDisplay, matcher: DisplayModeMatcher? = nil) {
        self.settings = settings
        self.display = display
        self.matcher = matcher
    }

    /// A planner with the given profile, sound on, that no settings menu changes.
    public init(profile: StreamProfile, display: any CaptureDisplay) {
        self.init(
            settings: StreamSettings(store: FixedPreferences(StreamPreferences(profile: profile, audioEnabled: true, displayId: nil))),
            display: display)
    }

    /// The event to submit after the session went from `previous` to `state`, or nil. A stream
    /// that cannot be planned (no display, no common codec) is reported as `mirroringFailed`.
    /// A retry that connected again streams only if the session it replaces was streaming.
    public func event(from previous: SenderState, to state: SenderState) -> SenderEvent? {
        guard previous.startsStreamOnceReady, case .ready(let link) = state else { return nil }
        return event(for: link)
    }

    /// The event that starts a stream on a connected link, planned like the first one.
    public func event(for link: LiveLink) -> SenderEvent {
        let preferences = settings.preferences
        if preferences.matchTV { match(link.receiver.display, preferences.profile) } else { matcher?.restore() }
        guard let video = negotiate(for: link.receiver, profile: preferences.profile) else { return .mirroringFailed }
        let playsPcm = link.receiver.audioCodecs.contains(Self.pcm.codec)
        return .startRequested(StreamStart(
            video: video, audio: preferences.audioEnabled && playsPcm ? Self.pcm : nil,
            fit: preferences.fillScreen ? .crop : .stretch))
    }

    private func match(_ tv: DisplayMode, _ profile: StreamProfile) {
        matcher?.match(tv: Resolution(width: tv.width, height: tv.height), limit: profile.maxResolution)
    }

    private func negotiate(for receiver: ReceiverInfo, profile: StreamProfile) -> StreamConfig? {
        guard let mac = display.pixelSize() else { return nil }
        return try? StreamConfigNegotiator.negotiate(
            tvDisplay: Resolution(width: receiver.display.width, height: receiver.display.height),
            tvVideoCodecs: receiver.videoCodecs,
            macDisplay: mac,
            profile: profile)
    }
}

private extension SenderState {
    /// States that stream as soon as the receiver accepts this Mac and the session is `ready`.
    var startsStreamOnceReady: Bool {
        switch self {
        case .handshaking, .pairing: return true
        case .reconnecting(let retry): return retry.wasStreaming
        default: return false
        }
    }
}

/// Preferences that never change and are not saved anywhere.
private struct FixedPreferences: PreferencesStore {
    private let preferences: StreamPreferences

    init(_ preferences: StreamPreferences) { self.preferences = preferences }

    func load() -> StreamPreferences { preferences }
    func save(_ preferences: StreamPreferences) {}
}
