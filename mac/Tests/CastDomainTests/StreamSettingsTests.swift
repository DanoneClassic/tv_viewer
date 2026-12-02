import CastDomain
import Foundation
import Testing
import TestSupport

/// What the user chose in the settings (profile, sound, which Mac display) and where it is kept.
@Suite struct StreamSettingsTests {
    @Test func freshSettingsAreLowLatencyWithSoundOnTheMainDisplay() {
        let settings = StreamSettings(store: InMemoryPreferencesStore())

        #expect(settings.preferences == StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: nil))
    }

    @Test func settingsStartFromWhatWasSavedBefore() {
        let saved = StreamPreferences(profile: .quality, audioEnabled: false, displayId: 7)

        let settings = StreamSettings(store: InMemoryPreferencesStore(saved))

        #expect(settings.preferences == saved)
    }

    @Test func aChangeIsVisibleAtOnceAndSavedInTheStore() {
        let store = InMemoryPreferencesStore()
        let settings = StreamSettings(store: store)

        settings.update { $0.audioEnabled = false }

        #expect(settings.preferences.audioEnabled == false)
        #expect(store.load() == StreamPreferences(profile: .lowLatency, audioEnabled: false, displayId: nil))
        #expect(store.saveCount == 1)
    }

    @Test func changesAddUp() {
        let settings = StreamSettings(store: InMemoryPreferencesStore())

        settings.update { $0.profile = .balanced }
        settings.update { $0.displayId = 3 }

        #expect(settings.preferences == StreamPreferences(profile: .balanced, audioEnabled: true, displayId: 3))
    }
}
