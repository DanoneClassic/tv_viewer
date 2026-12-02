import Foundation

/// The system's "open at login" switch for this app (SMAppService on the Mac).
public protocol LaunchAtLogin: Sendable {
    /// Whether the app will open at login right now.
    var isEnabled: Bool { get }

    /// Turns it on or off. Throws when the system refuses, for example while the user still has to
    /// approve the login item in System Settings.
    func setEnabled(_ enabled: Bool) throws
}
