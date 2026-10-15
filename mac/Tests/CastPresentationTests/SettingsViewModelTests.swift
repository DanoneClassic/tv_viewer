import CastDomain
import Foundation
import Testing
import TestSupport
@testable import CastPresentation

private let main = DisplayOption(id: 1, size: Resolution(width: 3024, height: 1964), isMain: true)
private let external = DisplayOption(id: 7, size: Resolution(width: 3840, height: 2160), isMain: false)

@MainActor private struct Rig {
    let store: InMemoryPreferencesStore
    let settings: StreamSettings
    let displays: FakeDisplayList
    let login: FakeLaunchAtLogin
    let viewModel: SettingsViewModel

    init(
        saved: StreamPreferences = .standard, displays connected: [DisplayOption] = [main],
        login: FakeLaunchAtLogin = FakeLaunchAtLogin()
    ) {
        store = InMemoryPreferencesStore(saved)
        settings = StreamSettings(store: store)
        displays = FakeDisplayList(connected)
        self.login = login
        viewModel = SettingsViewModel(settings: settings, displays: displays, launchAtLogin: login) { [changes] in
            changes.increment()
        }
    }

    /// How many times the stream-affecting settings reported a change (the running stream restarts on each).
    var streamChanges: Int { changes.count }
    private let changes = ChangeCounter()
}

private final class ChangeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func increment() { lock.withLock { value += 1 } }
    var count: Int { lock.withLock { value } }
}

/// The settings section of the menu: profile, sound, which Mac display, launch at login.
@MainActor @Suite struct SettingsViewModelTests {
    // MARK: profile and sound

    @Test func theMenuStartsFromTheSavedChoices() {
        let rig = Rig(saved: StreamPreferences(profile: .quality, audioEnabled: false, displayId: nil))

        #expect(rig.viewModel.profile == .quality)
        #expect(!rig.viewModel.audioEnabled)
    }

    @Test func everyProfileIsOffered() {
        #expect(Rig().viewModel.profiles == [.lowLatency, .balanced, .quality])
    }

    @Test(arguments: [StreamProfile.balanced, .quality, .lowLatency])
    func aChosenProfileIsShownAndSaved(profile: StreamProfile) {
        let rig = Rig()

        rig.viewModel.selectProfile(profile)

        #expect(rig.viewModel.profile == profile)
        #expect(rig.settings.preferences.profile == profile)
        #expect(rig.store.load().profile == profile)
    }

    @Test(arguments: [false, true])
    func theSoundSwitchIsShownAndSaved(enabled: Bool) {
        let rig = Rig(saved: StreamPreferences(profile: .lowLatency, audioEnabled: !enabled, displayId: nil))

        rig.viewModel.setAudioEnabled(enabled)

        #expect(rig.viewModel.audioEnabled == enabled)
        #expect(rig.store.load().audioEnabled == enabled)
    }

    // MARK: match TV (T8.7)

    @Test(arguments: [true, false])
    func theMatchTvSwitchIsShownAndSaved(enabled: Bool) {
        let rig = Rig(saved: StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: nil, matchTV: !enabled))
        #expect(rig.viewModel.matchTV == !enabled)

        rig.viewModel.setMatchTV(enabled)

        #expect(rig.viewModel.matchTV == enabled)
        #expect(rig.store.load().matchTV == enabled)
    }

    // MARK: fill the screen (ADR-009)

    @Test(arguments: [true, false])
    func theFillScreenSwitchIsShownAndSaved(enabled: Bool) {
        let rig = Rig(saved: StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: nil, fillScreen: !enabled))
        #expect(rig.viewModel.fillScreen == !enabled)

        rig.viewModel.setFillScreen(enabled)

        #expect(rig.viewModel.fillScreen == enabled)
        #expect(rig.store.load().fillScreen == enabled)
    }

    @Test func theFillScreenRowHasItsOwnString() {
        #expect(L10n.allKeys.contains("settings.fillScreen"))
    }

    @Test func theMatchTvRowHasItsOwnString() {
        #expect(L10n.allKeys.contains("settings.matchTV"))
    }

    @Test func profileAndSoundChangesDoNotDisturbEachOther() {
        let rig = Rig()

        rig.viewModel.setAudioEnabled(false)
        rig.viewModel.selectProfile(.balanced)

        #expect(rig.store.load() == StreamPreferences(profile: .balanced, audioEnabled: false, displayId: nil))
    }

    // MARK: display

    @Test func withNoChoiceTheMainDisplayIsSelected() {
        let rig = Rig(displays: [main, external])

        rig.viewModel.refreshDisplays()

        #expect(rig.viewModel.displays == [main, external])
        #expect(rig.viewModel.selectedDisplay == main)
    }

    @Test func aChosenExternalDisplayIsSavedAndSelected() {
        let rig = Rig(displays: [main, external])
        rig.viewModel.refreshDisplays()

        rig.viewModel.selectDisplay(external)

        #expect(rig.viewModel.selectedDisplay == external)
        #expect(rig.store.load().displayId == 7)
    }

    /// The main display is the default and follows the system, so choosing it forgets the id.
    @Test func choosingTheMainDisplayAgainFollowsTheSystemMainDisplay() {
        let rig = Rig(saved: StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: 7), displays: [main, external])
        rig.viewModel.refreshDisplays()

        rig.viewModel.selectDisplay(main)

        #expect(rig.viewModel.selectedDisplay == main)
        #expect(rig.store.load().displayId == nil)
    }

    @Test func aChoiceThatWasUnpluggedShowsTheMainDisplay() {
        let rig = Rig(saved: StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: 7), displays: [main, external])
        rig.viewModel.refreshDisplays()
        #expect(rig.viewModel.selectedDisplay == external)

        rig.displays.set([main])
        rig.viewModel.refreshDisplays()

        #expect(rig.viewModel.selectedDisplay == main)
    }

    @Test func theDisplayChoiceIsOfferedOnlyWithSeveralDisplays() {
        let rig = Rig(displays: [main])
        rig.viewModel.refreshDisplays()
        #expect(!rig.viewModel.offersDisplayChoice)

        rig.displays.set([main, external])
        rig.viewModel.refreshDisplays()
        #expect(rig.viewModel.offersDisplayChoice)
    }

    // MARK: launch at login

    @Test func launchAtLoginShowsTheSystemSetting() {
        #expect(Rig(login: FakeLaunchAtLogin(enabled: true)).viewModel.launchAtLogin)
        #expect(!Rig(login: FakeLaunchAtLogin(enabled: false)).viewModel.launchAtLogin)
    }

    @Test(arguments: [true, false])
    func launchAtLoginIsPassedToTheSystem(enabled: Bool) {
        let rig = Rig(login: FakeLaunchAtLogin(enabled: !enabled))

        rig.viewModel.setLaunchAtLogin(enabled)

        #expect(rig.login.isEnabled == enabled)
        #expect(rig.viewModel.launchAtLogin == enabled)
        #expect(!rig.viewModel.launchAtLoginFailed)
    }

    /// The system may ask the user to approve the item first: the switch snaps back and says why.
    @Test func aRefusedLaunchAtLoginSnapsBackAndIsReported() {
        let rig = Rig(login: FakeLaunchAtLogin(enabled: false, refusing: true))

        rig.viewModel.setLaunchAtLogin(true)

        #expect(!rig.viewModel.launchAtLogin)
        #expect(rig.viewModel.launchAtLoginFailed)
    }

    @Test func theNextSuccessfulChangeClearsTheReport() {
        let login = FakeLaunchAtLogin(enabled: false)
        let rig = Rig(login: login)
        login.refuseChanges()
        rig.viewModel.setLaunchAtLogin(true)
        #expect(rig.viewModel.launchAtLoginFailed)

        login.allowChanges()
        rig.viewModel.setLaunchAtLogin(true)

        #expect(rig.viewModel.launchAtLogin)
        #expect(!rig.viewModel.launchAtLoginFailed)
    }

    // MARK: settings apply live

    @Test func everyStreamSettingReportsItsChangeSoTheRunningStreamRestarts() {
        let rig = Rig(saved: .standard, displays: [main, external])

        rig.viewModel.selectProfile(.quality)
        rig.viewModel.setAudioEnabled(false)
        rig.viewModel.setMatchTV(false)
        rig.viewModel.setFillScreen(true)
        rig.viewModel.selectDisplay(external)

        #expect(rig.streamChanges == 5)
    }

    @Test func choosingWhatIsAlreadyChosenDoesNotRestartTheStream() {
        let rig = Rig(saved: StreamPreferences(profile: .quality, audioEnabled: true, displayId: nil, matchTV: true, fillScreen: false))

        rig.viewModel.selectProfile(.quality)
        rig.viewModel.setAudioEnabled(true)
        rig.viewModel.setMatchTV(true)
        rig.viewModel.setFillScreen(false)

        #expect(rig.streamChanges == 0)
    }

    @Test func launchAtLoginDoesNotTouchTheStream() {
        let rig = Rig()

        rig.viewModel.setLaunchAtLogin(true)

        #expect(rig.streamChanges == 0)
    }
}
