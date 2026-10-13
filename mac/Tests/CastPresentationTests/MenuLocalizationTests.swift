import CastDomain
import Foundation
import Testing
@testable import CastPresentation

/// The strings the T6.1 menu needs. Both languages must define each of them
/// (`LocalizationTests` keeps the two tables equal to `L10n.allKeys`).
@Suite struct MenuLocalizationTests {
    @Test(arguments: [
        "menu.addTV", "action.startMirroring", "action.stop", "action.cancel",
        "status.streaming", "status.noAudio",
        "settings.title", "settings.profile", "settings.audio", "settings.display", "settings.display.item",
        "settings.display.main", "settings.launchAtLogin", "settings.launchAtLogin.failed", "settings.appliesNext",
    ])
    func theMenuKeyIsDefined(key: String) {
        #expect(L10n.allKeys.contains(key))
    }

    @Test(arguments: [
        (StreamProfile.lowLatency, "settings.profile.lowLatency"),
        (.balanced, "settings.profile.balanced"),
        (.quality, "settings.profile.quality"),
    ])
    func everyProfileHasItsOwnTitleKey(profile: StreamProfile, key: String) {
        #expect(profile.titleKey == key)
        #expect(L10n.allKeys.contains(key))
    }

    /// The old caption above the address field is replaced by the "Add TV…" button.
    @Test func theAddressCaptionIsGone() {
        #expect(!L10n.allKeys.contains("menu.connectTo"))
    }
}
