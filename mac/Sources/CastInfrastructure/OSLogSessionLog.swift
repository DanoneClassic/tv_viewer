import CastDomain
import Foundation
import OSLog

/// The session log in the unified log (T8.6): `log stream --predicate 'subsystem == "dev.tvcast.mac"'`.
/// Transitions are `notice` (kept on disk); keepalive lines are `debug` (`--level debug` to see them).
/// Entries hold case names only, so they are logged as public.
public struct OSLogSessionLog: SessionLog {
    public static let subsystem = "dev.tvcast.mac"
    public static let category = "session"

    public init() {}

    public func record(_ entry: SessionLogEntry) {
        let logger = Logger(subsystem: Self.subsystem, category: Self.category)
        let message = entry.message
        if entry.isRoutine {
            logger.debug("\(message, privacy: .public)")
        } else {
            logger.notice("\(message, privacy: .public)")
        }
    }
}
