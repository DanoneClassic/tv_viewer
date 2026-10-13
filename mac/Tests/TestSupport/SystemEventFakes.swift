import CastDomain
import Foundation

/// Sleep and wake notifications the test sends by hand.
public final class FakeSystemPowerEvents: SystemPowerEvents, @unchecked Sendable {
    private let stream: AsyncStream<PowerEvent>
    private let sink: AsyncStream<PowerEvent>.Continuation

    public init() {
        (stream, sink) = AsyncStream.makeStream(of: PowerEvent.self)
    }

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
