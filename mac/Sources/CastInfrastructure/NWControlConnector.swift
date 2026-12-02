import CastDomain
import Foundation

/// Opens `NWControlChannel`s and presents them in the session's vocabulary: channel events become
/// `SenderEvent`s and frame effects become control messages (SenderWireMapping).
public struct NWControlConnector: ControlConnector {
    public init() {}

    public func open(_ endpoint: Endpoint) -> any ControlConnection {
        NWControlConnection(channel: NWControlChannel(endpoint: endpoint))
    }
}

private struct NWControlConnection: ControlConnection {
    let channel: NWControlChannel

    func events() -> AsyncStream<SenderEvent> {
        let channelEvents = channel.start()
        return AsyncStream { continuation in
            let relay = Task {
                for await event in channelEvents { continuation.yield(SenderWireMapping.event(for: event)) }
                continuation.finish()
            }
            continuation.onTermination = { _ in relay.cancel() }
        }
    }

    func send(_ effect: SenderEffect) async throws {
        guard let message = SenderWireMapping.message(for: effect) else { return }
        try await channel.send(message)
    }

    func resolvedPeer() -> PeerAddress? {
        channel.resolvedPeer()
    }

    func close() {
        channel.close()
    }
}

extension KeychainTrustStore: TrustSaver {}
