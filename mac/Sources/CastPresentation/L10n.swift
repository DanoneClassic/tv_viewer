import CastDomain
import Foundation

/// User-facing strings. The text lives in mac/Resources/<lang>.lproj/Localizable.strings (+ .stringsdict), which the
/// app bundle carries; views look it up by these keys and never write literals.
public enum L10n {
    public static let allKeys = [
        "menu.devices", "menu.searching", "menu.addTV", "menu.addressPlaceholder", "menu.connect",
        "status.connecting", "status.connected", "status.streaming", "status.noAudio", "status.reconnecting",
        "status.roundTrip",
        "pin.title", "pin.placeholder", "pin.attempts", "pin.rejected", "pin.checking", "pin.submit",
        "action.disconnect", "action.dismiss", "action.quit", "action.startMirroring", "action.stop", "action.cancel",
        "settings.title", "settings.profile", "settings.profile.lowLatency", "settings.profile.balanced",
        "settings.profile.quality", "settings.audio", "settings.display", "settings.display.item", "settings.display.main",
        "settings.launchAtLogin", "settings.launchAtLogin.failed", "settings.appliesNext", "settings.matchTV", "settings.fillScreen",
        "manual.error.empty", "manual.error.badPort",
        "failure.connection", "failure.timeout", "failure.versionMismatch", "failure.pairingFailed",
        "failure.protocolError", "failure.busy", "failure.mirroring", "failure.tvAppNotOpen",
    ]

    /// Keys whose text depends on a count; they live in Localizable.stringsdict (one/few/many/other
    /// in Russian), not in Localizable.strings.
    public static let pluralKeys = ["pin.attempts"]

    /// The string for `key` in the user's language, with `%@` / `%ld` filled from `arguments`.
    public static func string(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: NSLocalizedString(key, comment: ""), arguments: arguments)
    }
}

extension ManualEntryError {
    /// The localization key of the message shown under the address field.
    public var messageKey: String {
        switch self {
        case .empty: return "manual.error.empty"
        case .badPort: return "manual.error.badPort"
        }
    }
}

extension StreamProfile {
    /// The localization key of the profile's name in the settings.
    public var titleKey: String {
        switch self {
        case .lowLatency: return "settings.profile.lowLatency"
        case .balanced: return "settings.profile.balanced"
        case .quality: return "settings.profile.quality"
        }
    }
}
