import CastDomain
import CastProtocol
import Foundation
import Network

public enum MediaSenderError: Error, Equatable, Sendable {
    /// The sender was closed; the stream is over.
    case closed
}

/// How the media channel is opened (docs/protocol.md §3).
enum UDPMediaSetup {
    static func parameters() -> NWParameters {
        let parameters = NWParameters(dtls: nil, udp: NWProtocolUDP.Options())
        // Wi-Fi WMM video access category: queued ahead of best-effort traffic.
        parameters.serviceClass = .interactiveVideo
        parameters.includePeerToPeer = false
        return parameters
    }

    /// Errors that lose the frame being sent but leave the channel usable (ADR-002: freshness
    /// over completeness; the receiver recovers with KEYFRAME_REQUEST).
    static func isTransient(_ error: NWError) -> Bool {
        guard case .posix(let code) = error else { return false }
        return [.ECONNREFUSED, .ENOBUFS, .EHOSTUNREACH, .ENETUNREACH].contains(code)
    }
}

/// The `MediaSender` adapter: one UDP flow to the receiver's media port (T4.3). A frame's
/// datagrams go out in batches paced by `SendSchedule` (a large IDR in one burst overruns
/// access-point queues); `send` returns once the last one was handed to the network.
/// Unchecked Sendable: `closed` is only touched under `lock`; NWConnection is thread-safe.
public final class UDPMediaSender: MediaSender, @unchecked Sendable {
    private let connection: NWConnection
    private let lock = NSLock()
    private var closed = false

    public init(host: NWEndpoint.Host, port: UInt16) {
        connection = NWConnection(
            host: host, port: NWEndpoint.Port(integerLiteral: port), using: UDPMediaSetup.parameters())
        connection.start(queue: DispatchQueue(label: "dev.tvcast.media-sender", qos: .userInteractive))
    }

    deinit {
        connection.cancel()
    }

    public func send(_ datagrams: [Data]) async throws {
        let chunks = SendSchedule.chunks(count: datagrams.count)
        guard let final = chunks.last else { return }
        guard !lock.withLock({ closed }) else { throw MediaSenderError.closed }
        // A connection still waiting for a network path never completes the send; cancelling
        // the stream cancels the connection, which completes it with an error.
        try await withTaskCancellationHandler {
            for chunk in chunks.dropLast() {
                connection.batch { sendIdempotent(datagrams[chunk]) }
                try await Task.sleep(for: SendSchedule.pauseBetweenChunks)
            }
            if let error = await sendAwaitingLast(datagrams[final]), !UDPMediaSetup.isTransient(error) {
                throw error
            }
        } onCancel: {
            self.close()
        }
    }

    private func sendIdempotent(_ datagrams: ArraySlice<Data>) {
        for datagram in datagrams {
            connection.send(content: datagram, completion: .idempotent)
        }
    }

    /// Sends `datagrams` as one batch and waits until the last one was processed.
    private func sendAwaitingLast(_ datagrams: ArraySlice<Data>) async -> NWError? {
        await withCheckedContinuation { (done: CheckedContinuation<NWError?, Never>) in
            connection.batch {
                sendIdempotent(datagrams.dropLast())
                connection.send(content: datagrams.last, completion: .contentProcessed { done.resume(returning: $0) })
            }
        }
    }

    public func close() {
        lock.withLock { closed = true }
        connection.cancel()
    }
}
