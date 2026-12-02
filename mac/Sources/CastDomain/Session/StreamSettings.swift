import Foundation

/// What the user can choose for the stream (T6.1): the quality profile, whether sound is mirrored
/// and which Mac display is captured. They apply the next time a stream starts.
public struct StreamPreferences: Sendable, Equatable {
    /// Another profile negotiates another stream, so the rungs learnt for the old one are dropped.
    public var profile: StreamProfile {
        didSet { if profile != oldValue { pixelRateRungs = [:] } }
    }
    public var audioEnabled: Bool
    /// The chosen display; nil follows the main display.
    public var displayId: UInt32?
    /// Switch the captured display to the TV's aspect ratio while mirroring (T8.7).
    public var matchTV: Bool
    /// Crop the display's edges so the picture fills the TV undistorted (ADR-009); off stretches the whole display.
    public var fillScreen: Bool
    /// The pixel-rate rung each TV needed (docs/protocol.md §5.1), by receiver deviceId; its next
    /// stream starts there. Not chosen by the user: the sender learns it.
    public var pixelRateRungs: [String: Int] = [:]

    /// docs/protocol.md §5.2: lowLatency is the default profile.
    public static let standard = StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: nil)

    public init(profile: StreamProfile, audioEnabled: Bool, displayId: UInt32?, matchTV: Bool = true, fillScreen: Bool = false) {
        self.profile = profile
        self.audioEnabled = audioEnabled
        self.displayId = displayId
        self.matchTV = matchTV
        self.fillScreen = fillScreen
    }
}

/// Keeps the preferences between launches (UserDefaults on the Mac).
public protocol PreferencesStore: Sendable {
    /// What was saved, with `StreamPreferences.standard` for anything never chosen.
    func load() -> StreamPreferences
    func save(_ preferences: StreamPreferences)
}

/// The live preferences. The menu writes them, the stream planner reads them when a stream starts,
/// so one lock-protected value is shared between the main actor and the session worker.
public final class StreamSettings: @unchecked Sendable {
    private let store: any PreferencesStore
    private let lock = NSLock()
    private var current: StreamPreferences

    public init(store: any PreferencesStore) {
        self.store = store
        current = store.load()
    }

    public var preferences: StreamPreferences { lock.withLock { current } }

    /// Applies `change` and saves the result.
    public func update(_ change: (inout StreamPreferences) -> Void) {
        lock.withLock {
            change(&current)
            store.save(current)
        }
    }
}
