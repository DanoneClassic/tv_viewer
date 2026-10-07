import CastDomain
import Foundation

/// A device browser the test feeds by hand.
public final class FakeDeviceBrowser: DeviceBrowser, @unchecked Sendable {
    private let stream: AsyncStream<BrowseEvent>
    private let sink: AsyncStream<BrowseEvent>.Continuation
    private let lock = NSLock()
    private var stops = 0

    public init() {
        (stream, sink) = AsyncStream.makeStream(of: BrowseEvent.self)
    }

    public func start() -> AsyncStream<BrowseEvent> { stream }

    public func stop() {
        lock.withLock { stops += 1 }
        sink.finish()
    }

    public func push(_ event: BrowseEvent) { sink.yield(event) }
    public var stopCount: Int { lock.withLock { stops } }
}
