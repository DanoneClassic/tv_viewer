import CastDomain
import Foundation

/// An audio capture whose buffers the test delivers by hand.
public final class FakeAudioSource: AudioSource, @unchecked Sendable {
    private let lock = NSLock()
    private var sink: AudioSink?
    private var stops = 0
    private let startFailure: Error?
    private let startedSignal: AsyncStream<Void>
    private let startedSink: AsyncStream<Void>.Continuation

    public init(failingStartWith startFailure: Error? = nil) {
        self.startFailure = startFailure
        (startedSignal, startedSink) = AsyncStream.makeStream(of: Void.self)
    }

    public func start(into sink: AudioSink) async throws {
        defer { startedSink.yield() }
        if let startFailure { throw startFailure }
        lock.withLock { self.sink = sink }
    }

    public func stop() async {
        lock.withLock { stops += 1 }
    }

    /// Waits until `start` was called (whether it succeeded or not).
    public func started() async {
        var iterator = startedSignal.makeAsyncIterator()
        _ = await iterator.next()
    }

    /// A stereo buffer of `frames` frames; `atUs` identifies it in the fake packetizer's datagrams.
    public func deliver(frames: Int, atUs time: Int64) {
        let silent = [Float](repeating: 0, count: frames)
        lock.withLock { sink }?.deliver(CapturedAudio(channels: [silent, silent], presentationTimeUs: time))
    }

    public func fail(_ error: Error) {
        lock.withLock { sink }?.fail(error)
    }

    /// The capture ends without an error, as if the system stopped it.
    public func end() {
        lock.withLock { sink }?.finish()
    }

    public var stopCount: Int { lock.withLock { stops } }
}

/// Packetizes a buffer of at least 240 frames into one datagram `[presentationTimeUs mod 256]`, and a
/// shorter one into none, as the real packetizer does while it gathers a 5 ms packet.
public struct FakeAudioPacketizer: AudioPacketizing {
    private let failure: Error?

    public init(failingWith failure: Error? = nil) { self.failure = failure }

    public mutating func datagrams(for audio: CapturedAudio) throws -> [Data] {
        if let failure { throw failure }
        guard (audio.channels.first?.count ?? 0) >= 240 else { return [] }
        return [Data([UInt8(truncatingIfNeeded: audio.presentationTimeUs)])]
    }
}
