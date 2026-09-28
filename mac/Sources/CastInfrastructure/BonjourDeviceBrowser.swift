import CastDomain
import Foundation
import Network

/// `DeviceBrowser` over NWBrowser (DNS-SD `_tvcast._tcp` with TXT records, docs/protocol.md §1).
/// A thin shell: BonjourBrowseTranslator decides the events, BrowserReaction the lifecycle.
/// Unchecked Sendable: `translator` is only touched on `queue`, where NWBrowser calls back.
public final class BonjourDeviceBrowser: DeviceBrowser, @unchecked Sendable {
    public static let serviceType = "_tvcast._tcp"

    private let browser: NWBrowser
    private let queue = DispatchQueue(label: "dev.tvcast.bonjour-browser")
    private var translator = BonjourBrowseTranslator()

    public init(serviceType: String = BonjourDeviceBrowser.serviceType, domain: String = "local.") {
        let parameters = NWParameters()
        parameters.includePeerToPeer = false
        browser = NWBrowser(for: .bonjourWithTXTRecord(type: serviceType, domain: domain), using: parameters)
    }

    public func start() -> AsyncStream<BrowseEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: BrowseEvent.self)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.publish(results, to: continuation)
        }
        browser.stateUpdateHandler = { [weak self] state in
            self?.react(to: BrowserReaction(state), continuation)
        }
        continuation.onTermination = { [browser] _ in browser.cancel() }
        browser.start(queue: queue)
        return stream
    }

    public func stop() {
        browser.cancel()
    }

    private func publish(_ results: Set<NWBrowser.Result>, to continuation: AsyncStream<BrowseEvent>.Continuation) {
        let services = results.compactMap { BonjourService(endpoint: $0.endpoint, metadata: $0.metadata) }
        translator.update(services).forEach { continuation.yield($0) }
    }

    private func react(to reaction: BrowserReaction, _ continuation: AsyncStream<BrowseEvent>.Continuation) {
        switch reaction {
        case .none:
            return
        case .reset:
            translator.reset().forEach { continuation.yield($0) }
        case .resetAndFinish:
            translator.reset().forEach { continuation.yield($0) }
            continuation.finish()
        case .finish:
            continuation.finish()
        }
    }
}
