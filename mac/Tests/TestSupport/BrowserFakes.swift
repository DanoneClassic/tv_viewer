import CastDomain
import Foundation

/// A device browser the test feeds by hand. Every `start()` begins a new browse; `push` feeds the latest.
public final class FakeDeviceBrowser: DeviceBrowser, @unchecked Sendable {
    private let lock = NSLock()
    private var sink: AsyncStream<BrowseEvent>.Continuation?
    private var pending: AsyncStream<BrowseEvent>?
    private var starts = 0
    private var stops = 0

    public init() {
        let (stream, sink) = AsyncStream.makeStream(of: BrowseEvent.self)
        self.sink = sink
        pending = stream
    }

    public func start() -> AsyncStream<BrowseEvent> {
        lock.withLock {
            starts += 1
            if let pending {
                self.pending = nil
                return pending
            }
            let (stream, sink) = AsyncStream.makeStream(of: BrowseEvent.self)
            self.sink = sink
            return stream
        }
    }

    public func stop() {
        let finishing = lock.withLock { () -> AsyncStream<BrowseEvent>.Continuation? in
            stops += 1
            return sink
        }
        finishing?.finish()
    }

    public func push(_ event: BrowseEvent) {
        _ = lock.withLock { sink }?.yield(event)
    }

    public var startCount: Int { lock.withLock { starts } }
    public var stopCount: Int { lock.withLock { stops } }
}
