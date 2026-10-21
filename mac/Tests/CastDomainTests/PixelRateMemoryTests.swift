import CastDomain
import Foundation
import Testing
import TestSupport

private func remembering(_ rungs: [String: Int], profile: StreamProfile = .lowLatency) -> StreamSettings {
    var preferences = StreamPreferences(profile: profile, audioEnabled: true, displayId: nil)
    preferences.pixelRateRungs = rungs
    return StreamSettings(store: InMemoryPreferencesStore(preferences))
}

/// docs/protocol.md §5.1 "Pixel-rate adaptation": the rung a TV needed is remembered per TV, so its
/// next stream starts there; choosing another profile starts every TV from the top again.
@Suite struct PixelRateMemoryTests {
    @Test func freshSettingsRememberNoRung() {
        #expect(StreamSettings(store: InMemoryPreferencesStore()).preferences.pixelRateRungs.isEmpty)
    }

    @Test func aRememberedRungIsSaved() {
        let store = InMemoryPreferencesStore()
        let settings = StreamSettings(store: store)

        settings.update { $0.pixelRateRungs["tv-1"] = 2 }

        #expect(store.load().pixelRateRungs == ["tv-1": 2])
    }

    @Test(arguments: [StreamProfile.balanced, .quality])
    func choosingAnotherProfileForgetsTheRungs(profile: StreamProfile) {
        let settings = remembering(["tv-1": 1, "tv-2": 2])

        settings.update { $0.profile = profile }

        #expect(settings.preferences.pixelRateRungs.isEmpty)
    }

    @Test func choosingTheSameProfileAgainKeepsTheRungs() {
        let settings = remembering(["tv-1": 1])

        settings.update { $0.profile = .lowLatency }

        #expect(settings.preferences.pixelRateRungs == ["tv-1": 1])
    }

    @Test func otherSettingsKeepTheRungs() {
        let settings = remembering(["tv-1": 1])

        settings.update {
            $0.audioEnabled = false
            $0.fillScreen = true
        }

        #expect(settings.preferences.pixelRateRungs == ["tv-1": 1])
    }
}
