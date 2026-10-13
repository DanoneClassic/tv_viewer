import CastDomain
import Foundation

/// A control connection the test drives by hand and inspects afterwards.
public final class FakeControlConnection: ControlConnection, @unchecked Sendable {
    private let lock = NSLock()
    private let stream: AsyncStream<SenderEvent>
    private let sink: AsyncStream<SenderEvent>.Continuation
    private var sentEffects: [SenderEffect] = []
    private var closeCalls = 0
    private var failSends = false
    private let peer: PeerAddress?

    public init(resolvedPeer: PeerAddress? = nil) {
        peer = resolvedPeer
        (stream, sink) = AsyncStream.makeStream(of: SenderEvent.self)
    }

    public func events() -> AsyncStream<SenderEvent> { stream }

    public func send(_ effect: SenderEffect) async throws {
        let shouldFail = lock.withLock { () -> Bool in
            sentEffects.append(effect)
            return failSends
        }
        if shouldFail { throw FakeSendError() }
    }

    public func resolvedPeer() -> PeerAddress? { peer }

    public func close() {
        lock.withLock { closeCalls += 1 }
        sink.finish()
    }

    /// What the receiver side of the connection reports to the session.
    public func push(_ event: SenderEvent) { sink.yield(event) }

    public func makeSendsFail() { lock.withLock { failSends = true } }
    public var sent: [SenderEffect] { lock.withLock { sentEffects } }
    public var closeCount: Int { lock.withLock { closeCalls } }
}

public struct FakeSendError: Error {}

/// Hands out one `FakeControlConnection` per `open`, remembering the endpoints.
public final class FakeControlConnector: ControlConnector, @unchecked Sendable {
    private let lock = NSLock()
    private var opened: [(endpoint: Endpoint, connection: FakeControlConnection)] = []

    private let peer: PeerAddress?

    /// Every connection it opens reports `resolvedPeer` as the address it reached.
    public init(resolvedPeer: PeerAddress? = nil) { peer = resolvedPeer }

    public func open(_ endpoint: Endpoint) -> any ControlConnection {
        let connection = FakeControlConnection(resolvedPeer: peer)
        lock.withLock { opened.append((endpoint, connection)) }
        return connection
    }

    public var endpoints: [Endpoint] { lock.withLock { opened.map(\.endpoint) } }
    public var connections: [FakeControlConnection] { lock.withLock { opened.map(\.connection) } }
}

/// Remembers saved tokens, or fails on demand.
public final class FakeTrustSaver: TrustSaver, @unchecked Sendable {
    public struct Failure: Error {}
    private let lock = NSLock()
    private var saved: [String: String] = [:]
    private let fails: Bool

    public init(failing: Bool = false) { fails = failing }

    public func save(pairingToken: String, forReceiver receiverId: String) throws {
        if fails { throw Failure() }
        lock.withLock { saved[receiverId] = pairingToken }
    }

    public var tokens: [String: String] { lock.withLock { saved } }
}

/// A session log that keeps every entry for inspection.
public final class FakeSessionLog: SessionLog, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [SessionLogEntry] = []

    public init() {}

    public func record(_ entry: SessionLogEntry) { lock.withLock { recorded.append(entry) } }

    public var entries: [SessionLogEntry] { lock.withLock { recorded } }
}

/// An activity assertion that records what the driver asked of it.
public final class FakeActivityAssertion: ActivityAssertion, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []

    public init() {}

    public func begin() { lock.withLock { recorded.append("begin") } }
    public func end() { lock.withLock { recorded.append("end") } }

    public var calls: [String] { lock.withLock { recorded } }
}
