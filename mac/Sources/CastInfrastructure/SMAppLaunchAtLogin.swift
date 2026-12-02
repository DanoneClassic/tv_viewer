import CastDomain
import ServiceManagement

/// The `LaunchAtLogin` of this Mac: the app's own login item (SMAppService.mainApp, macOS 13+).
/// It only works from the bundled app (`make mac-app`), not from `swift run`.
public struct SMAppLaunchAtLogin: LaunchAtLogin {
    public enum Failure: Error, Equatable {
        /// Registered, but the user must still allow it in System Settings, General, Login Items.
        case needsApproval
    }

    public init() {}

    public var isEnabled: Bool { Self.isEnabled(SMAppService.mainApp.status) }

    public func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        guard Self.isEnabled(service.status) != enabled else { return }
        if enabled {
            try service.register()
        } else {
            try service.unregister()
        }
        try Self.verify(service.status)
    }

    static func isEnabled(_ status: SMAppService.Status) -> Bool {
        status == .enabled
    }

    static func verify(_ status: SMAppService.Status) throws {
        if status == .requiresApproval { throw Failure.needsApproval }
    }
}
