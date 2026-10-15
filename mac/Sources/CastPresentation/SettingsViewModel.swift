import CastDomain
import Foundation
import Observation

/// The settings section of the menu: stream profile, sound, which Mac display is mirrored and
/// launch at login. Choices are saved at once and apply the next time a stream starts.
@MainActor @Observable
public final class SettingsViewModel {
    public private(set) var profile: StreamProfile
    public private(set) var audioEnabled: Bool
    /// "Match TV resolution" (T8.7).
    public private(set) var matchTV: Bool
    /// "Fill the screen" (ADR-009): crop instead of stretching.
    public private(set) var fillScreen: Bool
    public private(set) var displays: [DisplayOption] = []
    public private(set) var launchAtLogin: Bool
    /// Mirrors `settings` so that changing the display re-renders the views (the settings object
    /// itself is not observable).
    private var chosenDisplayId: UInt32?
    /// The system refused the last change of launch at login.
    public private(set) var launchAtLoginFailed = false

    private let settings: StreamSettings
    private let displayList: any DisplayList
    private let loginItem: any LaunchAtLogin

    public init(settings: StreamSettings, displays: any DisplayList, launchAtLogin: any LaunchAtLogin) {
        self.settings = settings
        self.displayList = displays
        self.loginItem = launchAtLogin
        profile = settings.preferences.profile
        audioEnabled = settings.preferences.audioEnabled
        matchTV = settings.preferences.matchTV
        fillScreen = settings.preferences.fillScreen
        chosenDisplayId = settings.preferences.displayId
        self.launchAtLogin = launchAtLogin.isEnabled
    }

    public let profiles = StreamProfile.allCases

    public func selectProfile(_ profile: StreamProfile) {
        settings.update { $0.profile = profile }
        self.profile = profile
    }

    public func setAudioEnabled(_ enabled: Bool) {
        settings.update { $0.audioEnabled = enabled }
        audioEnabled = enabled
    }

    public func setMatchTV(_ enabled: Bool) {
        settings.update { $0.matchTV = enabled }
        matchTV = enabled
    }

    public func setFillScreen(_ enabled: Bool) {
        settings.update { $0.fillScreen = enabled }
        fillScreen = enabled
    }

    /// Reads the connected displays; call when the settings are shown, since screens come and go.
    public func refreshDisplays() {
        displays = displayList.displays()
    }

    /// With one display there is nothing to choose.
    public var offersDisplayChoice: Bool { displays.count > 1 }

    /// The chosen display while it is connected, otherwise the main one.
    public var selectedDisplay: DisplayOption? {
        displays.first { $0.id == chosenDisplayId } ?? displays.first { $0.isMain } ?? displays.first
    }

    /// The main display is stored as "no choice", so it keeps following the system's main display.
    public func selectDisplay(_ display: DisplayOption) {
        let choice = display.isMain ? nil : display.id
        settings.update { $0.displayId = choice }
        chosenDisplayId = choice
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItem.setEnabled(enabled)
            launchAtLoginFailed = false
        } catch {
            launchAtLoginFailed = true
        }
        // Whatever the system ended up with is what the switch shows.
        launchAtLogin = loginItem.isEnabled
    }
}
