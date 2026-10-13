import CastDomain
import Foundation
import Network

/// `NetworkPathEvents` over NWPathMonitor. It passes every update on, noise included:
/// `NetworkChangeDetector` (in the session) decides what is a real change. Each `paths()` call
/// runs its own monitor until its stream is dropped.
public struct PathMonitorEvents: NetworkPathEvents {
    public init() {}

    public func paths() -> AsyncStream<NetworkPath> {
        let (stream, continuation) = AsyncStream.makeStream(of: NetworkPath.self)
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in continuation.yield(NetworkPath(path)) }
        continuation.onTermination = { _ in monitor.cancel() }
        monitor.start(queue: DispatchQueue(label: "dev.tvcast.path-monitor"))
        return stream
    }
}

extension NetworkPath {
    /// The interfaces in the order the system prefers them, so a switch of the preferred one shows.
    init(_ path: NWPath) {
        self.init(isSatisfied: path.status == .satisfied, interfaces: path.availableInterfaces.map(\.name))
    }
}
