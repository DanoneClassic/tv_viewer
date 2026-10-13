import Foundation

/// The `reconnecting` state (docs/architecture.md "Resilience (T7.3)"): wait for the attempt the
/// policy schedules, then reconnect to the same TV with its trusted token.
extension SenderSession {
    func reconnecting(_ current: SenderState, _ retry: Reconnection, _ event: SenderEvent, _ now: Int64) -> Transition {
        switch retry.phase {
        case .waiting(let due): return waitingForAttempt(current, retry, due, event, now)
        case .connecting: return attemptConnecting(current, retry, event, now)
        case .handshaking: return attemptHandshaking(current, retry, event, now)
        }
    }

    private func waitingForAttempt(
        _ current: SenderState, _ retry: Reconnection, _ due: Int64, _ event: SenderEvent, _ now: Int64
    ) -> Transition {
        guard event == .tick, now >= due else { return Transition(current) }
        return Transition(.reconnecting(retry.connecting()), [.openConnection(retry.tv.endpoint)])
    }

    private func attemptConnecting(_ current: SenderState, _ retry: Reconnection, _ event: SenderEvent, _ now: Int64) -> Transition {
        guard event == .connectionEstablished else { return Transition(current) }
        return Transition(.reconnecting(retry.handshaking(at: now)), [.sendHello(hello(for: retry.tv))])
    }

    private func attemptHandshaking(_ current: SenderState, _ retry: Reconnection, _ event: SenderEvent, _ now: Int64) -> Transition {
        guard case .helloAckReceived(let ack) = event, ack.status == .ok else { return Transition(current) }
        return Transition(.ready(LiveLink(tv: retry.tv, receiver: ack.receiver, openedAt: now)))
    }
}
