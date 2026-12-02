import CastDomain
import Foundation
import Testing
@testable import CastInfrastructure

/// Each test gets a throw-away defaults domain, so nothing touches the real app settings.
private func freshDefaults() -> UserDefaults {
    let name = "tvcast.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name) ?? .standard
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@Suite struct UserDefaultsPreferencesStoreTests {
    @Test func nothingSavedMeansTheStandardPreferences() {
        #expect(UserDefaultsPreferencesStore(defaults: freshDefaults()).load() == .standard)
    }

    @Test(arguments: [
        StreamPreferences(profile: .quality, audioEnabled: false, displayId: 724_390),
        StreamPreferences(profile: .balanced, audioEnabled: true, displayId: nil),
        StreamPreferences(profile: .lowLatency, audioEnabled: false, displayId: nil),
        StreamPreferences(profile: .balanced, audioEnabled: true, displayId: nil, matchTV: false),
        StreamPreferences(profile: .quality, audioEnabled: true, displayId: nil, fillScreen: true),
    ])
    func savedPreferencesComeBackAfterARestart(preferences: StreamPreferences) {
        let defaults = freshDefaults()
        UserDefaultsPreferencesStore(defaults: defaults).save(preferences)

        #expect(UserDefaultsPreferencesStore(defaults: defaults).load() == preferences)
    }

    @Test(arguments: [["tv-1": 2, "manual:10.0.0.5:47800": 1], [:]])
    func rememberedPixelRateRungsComeBackAfterARestart(rungs: [String: Int]) {
        let defaults = freshDefaults()
        var preferences = StreamPreferences(profile: .balanced, audioEnabled: true, displayId: nil)
        preferences.pixelRateRungs = ["old": 1]
        UserDefaultsPreferencesStore(defaults: defaults).save(preferences)
        preferences.pixelRateRungs = rungs
        UserDefaultsPreferencesStore(defaults: defaults).save(preferences)

        #expect(UserDefaultsPreferencesStore(defaults: defaults).load().pixelRateRungs == rungs)
    }

    /// Unreadable entries are dropped; a TV without a usable rung starts from the top.
    @Test func unreadableRungsAreForgotten() {
        let defaults = freshDefaults()
        defaults.set(["tv-1": 2, "tv-2": "high"] as [String: Any], forKey: UserDefaultsPreferencesStore.pixelRateRungsKey)

        #expect(UserDefaultsPreferencesStore(defaults: defaults).load().pixelRateRungs == ["tv-1": 2])
    }

    @Test func goingBackToTheMainDisplayForgetsTheChosenOne() {
        let defaults = freshDefaults()
        let store = UserDefaultsPreferencesStore(defaults: defaults)
        store.save(StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: 5))

        store.save(.standard)

        #expect(store.load().displayId == nil)
    }

    /// Settings saved before ADR-009 have no "Fill the screen": it is off.
    @Test func aMissingFillScreenIsOff() {
        let defaults = freshDefaults()
        UserDefaultsPreferencesStore(defaults: defaults).save(
            StreamPreferences(profile: .quality, audioEnabled: true, displayId: nil, fillScreen: true))
        defaults.removeObject(forKey: UserDefaultsPreferencesStore.fillScreenKey)

        #expect(!UserDefaultsPreferencesStore(defaults: defaults).load().fillScreen)
    }

    /// Settings saved before T8.7 have no "Match TV": it is on.
    @Test func aMissingMatchTvIsOn() {
        let defaults = freshDefaults()
        UserDefaultsPreferencesStore(defaults: defaults).save(StreamPreferences(profile: .quality, audioEnabled: true, displayId: nil, matchTV: false))
        defaults.removeObject(forKey: UserDefaultsPreferencesStore.matchTVKey)

        #expect(UserDefaultsPreferencesStore(defaults: defaults).load().matchTV)
    }

    /// A profile name from another version, or a damaged value, must not break the app.
    @Test func anUnknownProfileFallsBackToTheDefault() {
        let defaults = freshDefaults()
        let store = UserDefaultsPreferencesStore(defaults: defaults)
        store.save(StreamPreferences(profile: .quality, audioEnabled: false, displayId: nil))
        defaults.set("ultra", forKey: UserDefaultsPreferencesStore.profileKey)

        #expect(store.load() == StreamPreferences(profile: .lowLatency, audioEnabled: false, displayId: nil))
    }
}
