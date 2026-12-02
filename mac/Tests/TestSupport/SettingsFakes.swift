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

/// The connected displays, changeable by the test (plugging a screen in or out).
public final class FakeDisplayList: DisplayList, @unchecked Sendable {
    private let lock = NSLock()
    private var options: [DisplayOption]

    public init(_ options: [DisplayOption]) { self.options = options }

    public func displays() -> [DisplayOption] { lock.withLock { options } }

    public func set(_ options: [DisplayOption]) { lock.withLock { self.options = options } }
}

/// The login item switch of the system, in memory. It can refuse changes, as the system does when
/// the user has to approve the item first.
public final class FakeLaunchAtLogin: LaunchAtLogin, @unchecked Sendable {
    public struct Refusal: Error {}

    private let lock = NSLock()
    private var enabled: Bool
    private var refuses: Bool

    public init(enabled: Bool = false, refusing: Bool = false) {
        self.enabled = enabled
        self.refuses = refusing
    }

    public var isEnabled: Bool { lock.withLock { enabled } }

    public func setEnabled(_ enabled: Bool) throws {
        try lock.withLock {
            if refuses { throw Refusal() }
            self.enabled = enabled
        }
    }

    public func refuseChanges() { lock.withLock { refuses = true } }

    public func allowChanges() { lock.withLock { refuses = false } }
}
