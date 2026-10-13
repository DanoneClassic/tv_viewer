import CastDomain
import Foundation

/// Sleep and wake notifications the test sends by hand.
public final class FakeSystemPowerEvents: SystemPowerEvents, @unchecked Sendable {
    private let stream: AsyncStream<PowerEvent>
    private let sink: AsyncStream<PowerEvent>.Continuation
    private let lock = NSLock()
    private var ended = false

    public init() {
        (stream, sink) = AsyncStream.makeStream(of: PowerEvent.self)
        sink.onTermination = { [weak self] _ in self?.markEnded() }
    }

    /// Nobody listens any more: the consumer stopped iterating.
    public var isDropped: Bool { lock.withLock { ended } }

    private func markEnded() { lock.withLock { ended = true } }

    public func events() -> AsyncStream<PowerEvent> { stream }

    public func push(_ event: PowerEvent) { sink.yield(event) }
}

/// Network path updates the test sends by hand.
public final class FakeNetworkPathEvents: NetworkPathEvents, @unchecked Sendable {
    private let stream: AsyncStream<NetworkPath>
    private let sink: AsyncStream<NetworkPath>.Continuation

    public init() {
        (stream, sink) = AsyncStream.makeStream(of: NetworkPath.self)
    }

    public func paths() -> AsyncStream<NetworkPath> { stream }

    public func push(_ path: NetworkPath) { sink.yield(path) }
}
