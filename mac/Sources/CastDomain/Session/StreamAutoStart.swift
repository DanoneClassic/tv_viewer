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
        guard let ladder = ladder(for: link.receiver, profile: preferences.profile) else { return .mirroringFailed }
        let rung = min(preferences.pixelRateRungs[link.receiver.deviceId] ?? 0, ladder.count - 1)
        let playsPcm = link.receiver.audioCodecs.contains(Self.pcm.codec)
        return .startRequested(StreamStart(
            video: ladder[rung], audio: preferences.audioEnabled && playsPcm ? Self.pcm : nil,
            fit: preferences.fillScreen ? .crop : .stretch))
    }

    /// Remembers the next lower pixel-rate rung for the receiver on `link` (docs/protocol.md §5.1);
    /// false when it is already on the lowest one or its stream cannot be planned. The receiver's
    /// deviceId is the key, so a TV found again by another address keeps its rung.
    @discardableResult
    public func stepDown(for link: LiveLink) -> Bool {
        let receiverId = link.receiver.deviceId
        guard let ladder = ladder(for: link.receiver, profile: settings.preferences.profile) else { return false }
        var stepped = false
        settings.update { preferences in
            let next = (preferences.pixelRateRungs[receiverId] ?? 0) + 1
            guard next < ladder.count else { return }
            preferences.pixelRateRungs[receiverId] = next
            stepped = true
        }
        return stepped
    }

    private func match(_ tv: DisplayMode, _ profile: StreamProfile) {
        // A statement, not a lone optional-chained expression: Muter's schemata turn the latter into a non-void return.
        guard let matcher else { return }
        matcher.match(tv: Resolution(width: tv.width, height: tv.height), limit: profile.maxResolution)
    }

    /// The negotiated stream and the pixel-rate rungs below it.
    private func ladder(for receiver: ReceiverInfo, profile: StreamProfile) -> [StreamConfig]? {
        let tv = Resolution(width: receiver.display.width, height: receiver.display.height)
        guard let mac = display.pixelSize(),
              let negotiated = try? StreamConfigNegotiator.negotiate(
                tvDisplay: tv, tvVideoCodecs: receiver.videoCodecs, macDisplay: mac, profile: profile)
        else { return nil }
        return StreamConfigNegotiator.ladder(from: negotiated, tv: tv)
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
