import CastDomain
import Foundation
import Network

/// `DeviceBrowser` over NWBrowser (DNS-SD `_tvcast._tcp` with TXT records, docs/protocol.md §1).
/// A thin shell: BonjourBrowseTranslator decides the events, BrowserReaction the lifecycle.
/// A cancelled NWBrowser cannot start again, so every `start()` browses with a new one.
/// Unchecked Sendable: `current` is guarded by `lock`; each run's translator is only touched on `queue`.
public final class BonjourDeviceBrowser: DeviceBrowser, @unchecked Sendable {
    public static let serviceType = "_tvcast._tcp"

    private let descriptor: NWBrowser.Descriptor
    private let queue = DispatchQueue(label: "dev.tvcast.bonjour-browser")
    private let lock = NSLock()
    private var current: NWBrowser?

    public init(serviceType: String = BonjourDeviceBrowser.serviceType, domain: String = "local.") {
        descriptor = .bonjourWithTXTRecord(type: serviceType, domain: domain)
    }

    public func start() -> AsyncStream<BrowseEvent> {
        let parameters = NWParameters()
        parameters.includePeerToPeer = false
        let browser = NWBrowser(for: descriptor, using: parameters)
        let (stream, continuation) = AsyncStream.makeStream(of: BrowseEvent.self)
        let run = BrowseRun(continuation)
        browser.browseResultsChangedHandler = { results, _ in run.publish(results) }
        browser.stateUpdateHandler = { state in run.react(to: BrowserReaction(state)) }
        continuation.onTermination = { _ in browser.cancel() }
        let previous = lock.withLock { () -> NWBrowser? in
            defer { current = browser }
            return current
        }
        previous?.cancel()
        browser.start(queue: queue)
        return stream
    }

    public func stop() {
        lock.withLock { current }?.cancel()
    }
}

/// One browse: its own translator and event stream, touched only on the browser's queue.
private final class BrowseRun: @unchecked Sendable {
    private var translator = BonjourBrowseTranslator()
    private let continuation: AsyncStream<BrowseEvent>.Continuation

    init(_ continuation: AsyncStream<BrowseEvent>.Continuation) {
        self.continuation = continuation
    }

    func publish(_ results: Set<NWBrowser.Result>) {
        let services = results.compactMap { BonjourService(endpoint: $0.endpoint, metadata: $0.metadata) }
        translator.update(services).forEach { continuation.yield($0) }
    }

    func react(to reaction: BrowserReaction) {
        translator.handle(reaction).forEach { continuation.yield($0) }
        if reaction.endsStream { continuation.finish() }
    }
}
