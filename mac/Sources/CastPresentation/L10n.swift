import CastDomain
import Foundation

/// User-facing strings. The text lives in mac/Resources/<lang>.lproj/Localizable.strings, which the
/// app bundle carries; views look it up by these keys and never write literals.
public enum L10n {
    public static let allKeys = [
        "menu.devices", "menu.searching", "menu.connectTo", "menu.addressPlaceholder", "menu.connect",
        "status.connecting", "status.connected",
        "pin.title", "pin.placeholder", "pin.attempts", "pin.rejected", "pin.checking", "pin.submit",
        "action.disconnect", "action.dismiss", "action.quit",
        "manual.error.empty", "manual.error.badPort",
        "failure.connection", "failure.timeout", "failure.versionMismatch", "failure.pairingFailed",
        "failure.protocolError", "failure.busy", "failure.mirroring",
    ]

    /// The string for `key` in the user's language, with `%@` / `%d` filled from `arguments`.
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
