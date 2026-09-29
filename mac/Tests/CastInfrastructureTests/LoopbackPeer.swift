import Darwin
import Foundation
import Network

struct LoopbackError: Error, CustomStringConvertible {
    let description: String
}

/// A real NWListener on 127.0.0.1 with an ephemeral port, standing in for the TV's control
/// server in integration tests. Accepted connections come out of `accepted` in order.
final class LoopbackListener: @unchecked Sendable {
    let port: UInt16
    let accepted: AsyncStream<LoopbackPeer>
    private let listener: NWListener

    private init(listener: NWListener, port: UInt16, accepted: AsyncStream<LoopbackPeer>) {
        self.listener = listener
        self.port = port
        self.accepted = accepted
    }

    static func start() async throws -> LoopbackListener {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let queue = DispatchQueue(label: "dev.tvcast.tests.loopback-listener")
        let (accepted, sink) = AsyncStream.makeStream(of: LoopbackPeer.self)
        listener.newConnectionHandler = { connection in
            sink.yield(LoopbackPeer(connection))
        }
        let port = try await withCheckedThrowingContinuation { (ready: CheckedContinuation<UInt16, Error>) in
            let once = Once()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    once.run { ready.resume(returning: listener.port?.rawValue ?? 0) }
                case .failed(let error):
                    once.run { ready.resume(throwing: error) }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        return LoopbackListener(listener: listener, port: port, accepted: accepted)
    }

    func nextPeer() async throws -> LoopbackPeer {
        var iterator = accepted.makeAsyncIterator()
        guard let peer = await iterator.next() else { throw LoopbackError(description: "listener stopped") }
        return peer
    }

    func stop() {
        listener.cancel()
    }

    deinit {
        listener.cancel()
    }
}

/// The TV's end of one accepted control connection: raw bytes in and out.
final class LoopbackPeer: @unchecked Sendable {
    private let connection: NWConnection

    init(_ connection: NWConnection) {
        self.connection = connection
        connection.start(queue: DispatchQueue(label: "dev.tvcast.tests.loopback-peer"))
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            })
        }
    }

    /// Exactly `count` bytes, however TCP splits them.
    func read(_ count: Int) async throws -> Data {
        var data = Data()
        while data.count < count {
            let chunk = try await receive(max: count - data.count)
            guard !chunk.data.isEmpty else { throw LoopbackError(description: "EOF after \(data.count) of \(count) bytes") }
            data += chunk.data
        }
        return data
    }

    /// Everything until the channel closes its side; throws if it breaks instead.
    func readToEnd() async throws -> Data {
        var data = Data()
        while true {
            let chunk = try await receive(max: 65536)
            data += chunk.data
            if chunk.isComplete { return data }
        }
    }

    /// Orderly close: FIN after pending writes.
    func close() {
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [connection] _ in
            connection.cancel()
        })
    }

    /// Cancelling the waiting task (e.g. a test's time limit) cancels the connection, which
    /// completes the read with an error instead of hanging the whole test run.
    private func receive(max: Int) async throws -> (data: Data, isComplete: Bool) {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                connection.receive(minimumIncompleteLength: 1, maximumLength: max) { data, _, isComplete, error in
                    if let error { return done.resume(throwing: error) }
                    done.resume(returning: (data ?? Data(), isComplete))
                }
            }
        } onCancel: { [connection] in
            connection.cancel()
        }
    }
}

/// A plain BSD listening socket, used only where Network.framework cannot act as the peer:
/// closing with SO_LINGER 0 sends a TCP RST, which is how a receiver that crashed looks.
final class ResettingPeer: @unchecked Sendable {
    let port: UInt16
    private let listenFd: Int32

    init() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        listenFd = fd
        guard fd >= 0 else { throw LoopbackError(description: "socket() failed") }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                bind(fd, raw, length) == 0 && listen(fd, 1) == 0 && getsockname(fd, raw, &length) == 0
            }
        }
        guard bound else { throw LoopbackError(description: "bind/listen failed") }
        port = UInt16(bigEndian: address.sin_port)
    }

    /// Accepts one connection, then aborts it with an RST.
    func acceptAndReset() async throws {
        let fd = listenFd
        try await Task.detached {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { throw LoopbackError(description: "accept() failed") }
            var linger = Darwin.linger(l_onoff: 1, l_linger: 0)
            setsockopt(client, SOL_SOCKET, SO_LINGER, &linger, socklen_t(MemoryLayout<Darwin.linger>.size))
            close(client)
        }.value
    }

    deinit {
        close(listenFd)
    }
}

/// A loopback port that refuses connections: bound, never listening, and held until deinit so
/// no other listener (in this or a concurrent test process) can take it meanwhile.
final class RefusingPort: @unchecked Sendable {
    let port: UInt16
    private let fd: Int32

    init() throws {
        fd = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let socketFd = fd
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                bind(socketFd, raw, length) == 0 && getsockname(socketFd, raw, &length) == 0
            }
        }
        guard socketFd >= 0, bound else { throw LoopbackError(description: "bind failed") }
        port = UInt16(bigEndian: address.sin_port)
    }

    deinit {
        close(fd)
    }
}

/// Resumes a continuation at most once from a handler that may fire repeatedly.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func run(_ body: () -> Void) {
        let first = lock.withLock { () -> Bool in
            defer { done = true }
            return !done
        }
        if first { body() }
    }
}
