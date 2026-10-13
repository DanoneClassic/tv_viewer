import CastDomain
import Foundation

public struct FakeMirroringError: Error, Equatable {
    public let name: String
    public init(_ name: String) { self.name = name }
}

/// A screen whose frames the test delivers by hand; images are plain Ints.
public final class FakeScreenSource: ScreenSource, @unchecked Sendable {
    public typealias Image = Int

    private let lock = NSLock()
    private var sink: FrameSink<Int>?
    private var startedWith: CaptureConfiguration?
    private var stops = 0
    private let startFailure: Error?
    private let startedSignal: AsyncStream<Void>
    private let startedSink: AsyncStream<Void>.Continuation

    public init(failingStartWith startFailure: Error? = nil) {
        self.startFailure = startFailure
        (startedSignal, startedSink) = AsyncStream.makeStream(of: Void.self)
    }

    public func start(_ configuration: CaptureConfiguration, into sink: FrameSink<Int>) async throws {
        lock.withLock { startedWith = configuration }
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

    public func deliver(_ image: Int, atUs time: Int64) {
        lock.withLock { sink }?.deliver(CapturedFrame(image: image, presentationTimeUs: time))
    }

    public func fail(_ error: Error) {
        lock.withLock { sink }?.fail(error)
    }

    /// The capture ends without an error, as if the system stopped it.
    public func end() {
        lock.withLock { sink }?.finish()
    }

    public var configuration: CaptureConfiguration? { lock.withLock { startedWith } }
    public var stopCount: Int { lock.withLock { stops } }
}

/// An encoder that turns image `n` into the one-byte access unit `[n]`. A forced frame comes
/// out as a keyframe. It can hold a frame until released, drop chosen images, or fail.
public final class FakeVideoEncoder: VideoEncoder, @unchecked Sendable {
    public typealias Image = Int

    public struct Call: Sendable, Equatable {
        public let image: Int
        public let presentationTimeUs: Int64
        public let forced: Bool

        public init(image: Int, presentationTimeUs: Int64, forced: Bool) {
            self.image = image
            self.presentationTimeUs = presentationTimeUs
            self.forced = forced
        }
    }

    private let lock = NSLock()
    private let callStream: AsyncStream<Call>
    private let callSink: AsyncStream<Call>.Continuation
    private var holdNext = false
    private var gate: CheckedContinuation<Void, Never>?
    private var dropped: Set<Int> = []
    private var failure: Error?
    private var appliedRates: [RateControl] = []
    private var invalidations = 0

    public init() {
        (callStream, callSink) = AsyncStream.makeStream(of: Call.self)
    }

    public func encode(_ frame: CapturedFrame<Int>, forceKeyframe: Bool) async throws -> EncodedFrame? {
        let call = Call(image: frame.image, presentationTimeUs: frame.presentationTimeUs, forced: forceKeyframe)
        let holds = lock.withLock { () -> Bool in
            defer { holdNext = false }
            return holdNext
        }
        if holds {
            await withCheckedContinuation { continuation in
                lock.withLock { gate = continuation }
                callSink.yield(call)
            }
        } else {
            callSink.yield(call)
        }
        return try lock.withLock { () throws -> EncodedFrame? in
            if let failure { throw failure }
            guard !dropped.contains(frame.image) else { return nil }
            return EncodedFrame(
                data: Data([UInt8(truncatingIfNeeded: frame.image)]), nalLengthSize: 4, isKeyframe: forceKeyframe,
                parameterSets: [], presentationTimeUs: frame.presentationTimeUs)
        }
    }

    public func setRate(_ rate: RateControl) throws {
        lock.withLock { appliedRates.append(rate) }
    }

    public func invalidate() {
        lock.withLock { invalidations += 1 }
    }

    /// The next `encode` waits for `release()` after it was reported in `nextCall()`.
    public func holdNextFrame() { lock.withLock { holdNext = true } }

    public func release() {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            defer { gate = nil }
            return gate
        }
        waiting?.resume()
    }

    public func drop(image: Int) { lock.withLock { _ = dropped.insert(image) } }
    public func failEncoding(with error: Error) { lock.withLock { failure = error } }

    /// The next `encode` call, in order.
    public func nextCall() async -> Call? {
        var iterator = callStream.makeAsyncIterator()
        return await iterator.next()
    }

    public var rates: [RateControl] { lock.withLock { appliedRates } }
    public var invalidateCount: Int { lock.withLock { invalidations } }
}

/// Packetizes an access unit into one datagram that is the access unit itself.
public struct FakeVideoPacketizer: VideoPacketizing {
    private let failure: Error?

    public init(failingWith failure: Error? = nil) { self.failure = failure }

    public mutating func datagrams(for frame: EncodedFrame) throws -> [Data] {
        if let failure { throw failure }
        return [frame.data]
    }
}

/// Records every batch of datagrams; can fail sends.
public final class FakeMediaSender: MediaSender, @unchecked Sendable {
    private let lock = NSLock()
    private let batchStream: AsyncStream<[Data]>
    private let batchSink: AsyncStream<[Data]>.Continuation
    private var failure: Error?
    private var closes = 0

    public init() {
        (batchStream, batchSink) = AsyncStream.makeStream(of: [Data].self)
    }

    public func send(_ datagrams: [Data]) async throws {
        if let failure = lock.withLock({ failure }) { throw failure }
        batchSink.yield(datagrams)
    }

    public func close() {
        lock.withLock { closes += 1 }
    }

    public func failSending(with error: Error) { lock.withLock { failure = error } }

    /// The next batch sent, in order.
    public func nextBatch() async -> [Data]? {
        var iterator = batchStream.makeAsyncIterator()
        return await iterator.next()
    }

    public var closeCount: Int { lock.withLock { closes } }
}
