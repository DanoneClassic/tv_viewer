import Foundation

/// What the Mac's active network path is: whether it can reach anything, and over which
/// interfaces, most preferred first. An unsatisfied path has no interfaces worth comparing.
public struct NetworkPath: Sendable, Equatable {
    public let isSatisfied: Bool
    public let interfaces: [String]

    public init(isSatisfied: Bool, interfaces: [String]) {
        self.isSatisfied = isSatisfied
        self.interfaces = isSatisfied ? interfaces : []
    }
}

/// Turns the path monitor's stream of updates into real network changes (docs/architecture.md
/// "Resilience (T7.3)"): a path that differs from the last settled one and holds for `debounceMs`.
/// The first path seen is the starting point, not a change.
public struct NetworkChangeDetector: Sendable {
    private let debounceMs: Int64
    private var settled: NetworkPath?
    /// A path that differs from `settled`, and since when it has been reported.
    private var candidate: (path: NetworkPath, since: Int64)?

    public init(debounceMs: Int64 = 1_000) {
        self.debounceMs = debounceMs
    }

    public mutating func observe(_ path: NetworkPath, at now: Int64) {
        guard let settled else {
            settled = path
            return
        }
        if path == settled {
            candidate = nil
        } else if path != candidate?.path {
            candidate = (path, now)
        }
    }

    /// True, once, when the candidate path has held for the debounce time; it is settled then.
    public mutating func settle(at now: Int64) -> Bool {
        guard let candidate, now - candidate.since >= debounceMs else { return false }
        settled = candidate.path
        self.candidate = nil
        return true
    }
}
