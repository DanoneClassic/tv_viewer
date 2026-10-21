import CastDomain
import Foundation

/// The `PreferencesStore` of this Mac: the stream settings in UserDefaults. A value that is
/// missing or unreadable falls back to the standard one, so a damaged file never blocks the app.
public struct UserDefaultsPreferencesStore: PreferencesStore, @unchecked Sendable {
    // UserDefaults is documented as thread-safe, which is why `@unchecked Sendable` is sound.
    static let profileKey = "stream.profile"
    static let audioKey = "stream.audioEnabled"
    static let displayKey = "stream.displayId"
    static let matchTVKey = "stream.matchTV"
    static let fillScreenKey = "stream.fillScreen"
    static let pixelRateRungsKey = "stream.pixelRateRungs"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> StreamPreferences {
        let standard = StreamPreferences.standard
        var preferences = StreamPreferences(
            profile: defaults.string(forKey: Self.profileKey).flatMap(StreamProfile.init(rawValue:)) ?? standard.profile,
            audioEnabled: defaults.object(forKey: Self.audioKey) as? Bool ?? standard.audioEnabled,
            displayId: (defaults.object(forKey: Self.displayKey) as? Int).flatMap { UInt32(exactly: $0) },
            matchTV: defaults.object(forKey: Self.matchTVKey) as? Bool ?? standard.matchTV,
            fillScreen: defaults.object(forKey: Self.fillScreenKey) as? Bool ?? standard.fillScreen)
        preferences.pixelRateRungs = (defaults.dictionary(forKey: Self.pixelRateRungsKey) ?? [:]).compactMapValues { $0 as? Int }
        return preferences
    }

    public func save(_ preferences: StreamPreferences) {
        defaults.set(preferences.pixelRateRungs, forKey: Self.pixelRateRungsKey)
        defaults.set(preferences.profile.rawValue, forKey: Self.profileKey)
        defaults.set(preferences.audioEnabled, forKey: Self.audioKey)
        defaults.set(preferences.matchTV, forKey: Self.matchTVKey)
        defaults.set(preferences.fillScreen, forKey: Self.fillScreenKey)
        if let displayId = preferences.displayId {
            defaults.set(Int(displayId), forKey: Self.displayKey)
        } else {
            defaults.removeObject(forKey: Self.displayKey)
        }
    }
}
