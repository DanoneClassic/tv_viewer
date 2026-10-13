import CastDomain
import Foundation

/// A preferences store that keeps the last saved value in memory.
public final class InMemoryPreferencesStore: PreferencesStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: StreamPreferences
    private var saved = 0

    public init(_ initial: StreamPreferences = .standard) { stored = initial }

    public func load() -> StreamPreferences { lock.withLock { stored } }

    public func save(_ preferences: StreamPreferences) {
        lock.withLock {
            stored = preferences
            saved += 1
        }
    }

    public var saveCount: Int { lock.withLock { saved } }
}
