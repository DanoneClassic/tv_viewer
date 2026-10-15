import Foundation

/// Where the driver writes one line per handled event (T8.6), so a field test leaves a trail.
public protocol SessionLog: Sendable {
    func record(_ entry: SessionLogEntry)
}

/// One handled event in words: its name, the state before and after, and the effects' names.
/// Only case names (plus a BYE reason, a failure or a retry phase) are kept, never payloads, so no
/// pairing token, PIN, proof or address can reach the log.
public struct SessionLogEntry: Sendable, Equatable {
    public let event: String
    public let from: String
    public let to: String
    public let effects: [String]
    /// The state did not change and only keepalive or stream statistics happened.
    public let isRoutine: Bool
    /// Nothing happened at all (an idle tick): not worth a line.
    public let isQuiet: Bool

    public init(event: SenderEvent, from: SenderState, to: SenderState, effects: [SenderEffect]) {
        self.event = LogName.of(event)
        self.from = LogName.of(from)
        self.to = LogName.of(to)
        self.effects = effects.map(LogName.of)
        let unchanged = self.from == self.to
        isRoutine = unchanged && effects.allSatisfy(\.isRoutine)
        isQuiet = unchanged && effects.isEmpty
    }

    public var message: String {
        "\(event): \(from) -> \(to) [\(effects.joined(separator: ", "))]"
    }
}

/// Case names without their associated values.
enum LogName {
    static func caseName(_ value: Any) -> String {
        let described = String(describing: value)
        return described.firstIndex(of: "(").map { String(described[..<$0]) } ?? described
    }

    static func of(_ event: SenderEvent) -> String {
        guard case .byeReceived(let reason) = event else { return caseName(event) }
        return "byeReceived(\(caseName(reason)))"
    }

    static func of(_ state: SenderState) -> String {
        switch state {
        case .failed(let failure): return "failed(\(caseName(failure)))"
        case .reconnecting(let retry): return "reconnecting(\(caseName(retry.phase)))"
        default: return caseName(state)
        }
    }

    static func of(_ effect: SenderEffect) -> String {
        switch effect {
        case .sendBye(let reason): return "sendBye(\(caseName(reason)))"
        case .reportFailure(let failure): return "reportFailure(\(caseName(failure)))"
        default: return caseName(effect)
        }
    }
}

private extension SenderEffect {
    /// What a healthy live link does every second.
    var isRoutine: Bool {
        switch self {
        case .sendPing, .sendPong, .reportRoundTrip, .applyReceiverReport: return true
        default: return false
        }
    }
}
