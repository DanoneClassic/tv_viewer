import Foundation

/// The `reconnecting` state (docs/architecture.md "Resilience (T7.3)"): wait for the attempt the
/// policy schedules, then reconnect to the same TV with its trusted token.
extension SenderSession {
    func reconnecting(_ current: SenderState, _ retry: Reconnection, _ event: SenderEvent, _ now: Int64) -> Transition {
        switch event {
        case .stopRequested: return Transition(.idle, retry.phase.closing)
        case .connectRequested(let tv): return Transition(.connecting(tv), retry.phase.closing + [.openConnection(tv.endpoint)])
        case .systemWillSleep: return Transition(retry.wasStreaming ? .reconnecting(retry.asleep()) : .idle, retry.phase.closing)
        case .networkChanged: return networkChanged(current, retry, now)
        default: return attempt(current, retry, event, now)
        }
    }

    private func attempt(_ current: SenderState, _ retry: Reconnection, _ event: SenderEvent, _ now: Int64) -> Transition {
        switch retry.phase {
        case .waiting(let due): return waitingForAttempt(current, retry, due, event, now)
        case .connecting: return attemptConnecting(current, retry, event, now)
        case .handshaking(let helloSentAt): return attemptHandshaking(current, retry, helloSentAt, event, now)
        case .asleep: return woken(current, retry, event, now)
        }
    }

    private func waitingForAttempt(
        _ current: SenderState, _ retry: Reconnection, _ due: Int64, _ event: SenderEvent, _ now: Int64
    ) -> Transition {
        guard event == .tick, now >= due else { return Transition(current) }
        guard isTrusted(retry.tv) else { return ended(retry.outcome, []) }
        return Transition(.reconnecting(retry.connecting(at: now)), [.openConnection(retry.tv.endpoint)])
    }

    /// The new network is tried soon: the open attempt is dropped and the back-off starts over,
    /// within the same window. A sleeping retry waits for the wake.
    private func networkChanged(_ current: SenderState, _ retry: Reconnection, _ now: Int64) -> Transition {
        guard retry.phase != .asleep else { return Transition(current) }
        let closing = retry.phase.closing
        guard let next = retry.rescheduled(at: now, policy: reconnectPolicy) else { return ended(retry.outcome, closing) }
        return Transition(.reconnecting(next), closing)
    }

    /// The retry window starts at the wake, however long the Mac slept.
    private func woken(_ current: SenderState, _ retry: Reconnection, _ event: SenderEvent, _ now: Int64) -> Transition {
        guard event == .systemDidWake else { return Transition(current) }
        guard let fresh = retry.restarted(at: now, policy: reconnectPolicy) else { return ended(retry.outcome, []) }
        return Transition(.reconnecting(fresh))
    }

    private func attemptConnecting(_ current: SenderState, _ retry: Reconnection, _ event: SenderEvent, _ now: Int64) -> Transition {
        switch event {
        case .connectionEstablished:
            return Transition(.reconnecting(retry.handshaking(at: now)), [.sendHello(hello(for: retry.tv, intent: .reconnect))])
        case .connectionFailed, .disconnected:
            return attemptFailed(retry, [], now)
        case .tick where isOverdue(since: retry.attemptOpenedAt, limitMs: Self.attemptConnectTimeoutMs, now):
            // A Bonjour name that no longer resolves leaves the connection preparing, without an error.
            return attemptFailed(retry, [.closeConnection], now)
        default:
            return Transition(current)
        }
    }

    private func attemptHandshaking(
        _ current: SenderState, _ retry: Reconnection, _ helloSentAt: Int64, _ event: SenderEvent, _ now: Int64
    ) -> Transition {
        switch event {
        case .helloAckReceived(let ack):
            return attemptAnswered(retry, ack, now)
        case .byeReceived(let reason):
            guard ReconnectPolicy.keepsRetrying(afterAttemptBye: reason) else {
                return ended(SessionFailure(bye: reason), [.closeConnection])
            }
            return attemptFailed(retry, [.closeConnection], now)
        case .protocolErrorReceived, .unknownMessageReceived:
            return protocolError(current)
        case .disconnected:
            return attemptFailed(retry, [], now)
        case .tick where isOverdue(since: helloSentAt, limitMs: Self.handshakeTimeoutMs, now):
            return attemptFailed(retry, [.closeConnection], now)
        default:
            return Transition(current)
        }
    }

    /// A retry never asks for a PIN: a TV that forgot this Mac ends it, and leaves its PIN screen.
    private func attemptAnswered(_ retry: Reconnection, _ ack: HelloAck, _ now: Int64) -> Transition {
        switch ack.status {
        case .ok: return Transition(.ready(LiveLink(tv: retry.tv, receiver: ack.receiver, openedAt: now)))
        case .pairingRequired: return Transition(.idle, [.sendBye(.user), .closeConnection])
        case .versionMismatch: return versionMismatch()
        }
    }

    /// After `effects` closed the attempt: wait for the next one, or end as the loss said.
    private func attemptFailed(_ retry: Reconnection, _ effects: [SenderEffect], _ now: Int64) -> Transition {
        guard let next = retry.afterFailedAttempt(at: now, policy: reconnectPolicy) else { return ended(retry.outcome, effects) }
        return Transition(.reconnecting(next), effects)
    }
}

extension SenderSession {
    /// T8.6: how long an attempt may take to open its connection, like the handshake (§2.3).
    static let attemptConnectTimeoutMs: Int64 = 5_000
}

private extension ReconnectPhase {
    /// What ends the attempt this phase has open when the user cancels the retry.
    var closing: [SenderEffect] {
        switch self {
        case .waiting, .asleep: return []
        case .connecting: return [.closeConnection]
        case .handshaking: return [.sendBye(.user), .closeConnection]
        }
    }
}
