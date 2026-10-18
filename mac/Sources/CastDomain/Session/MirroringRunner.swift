import Foundation

/// Carries out the session's mirroring effects: starts a stream from the factory on
/// `startMirroring`, cancels it on `stopMirroring`, and passes keyframe requests and bitrate
/// changes to it. A stream that fails, or cannot be built, is reported as `mirroringFailed`.
/// Receiver reports adapt the running stream; a changed bitrate goes back to the session as
/// `reconfigureRequested`, which sends STREAM_RECONFIGURE and comes back here as `setBitrate`.
/// A receiver that cannot keep up with the pixel rate is reported as `pixelRateStepRequested`.
actor MirroringRunner {
    private let factory: (any MirroringFactory)?
    private let inbound: AsyncStream<SenderEvent>.Continuation
    private let clock: any MonotonicClock
    private var stream: (any MirroringStream)?
    private var adaptation: StreamAdaptation?
    /// Lives across streams: a step restarts the stream, and the hold-off must outlast the restart.
    private var overload = OverloadDetector()
    private var running: Task<Void, Never>?
    /// Forwards what the running stream announces (a lost audio path) to the session.
    private var watching: Task<Void, Never>?

    init(factory: (any MirroringFactory)?, inbound: AsyncStream<SenderEvent>.Continuation, clock: any MonotonicClock) {
        self.factory = factory
        self.inbound = inbound
        self.clock = clock
    }

    /// `receiver` is the endpoint of the current control connection, `peer` the address it reached.
    func perform(_ effect: SenderEffect, receiver: Endpoint?, peer: PeerAddress?) async {
        switch effect {
        case .startMirroring(let start, let mediaPort):
            begin(start, receiver: receiver, peer: peer, mediaPort: mediaPort)
        case .stopMirroring: end()
        case .forceKeyframe: await stream?.forceKeyframe()
        case .sendStreamReconfigure(let video): await setBitrate(video.bitrate)
        case .applyReceiverReport(let report): adapt(to: report)
        default: break
        }
    }

    private func begin(_ start: StreamStart, receiver: Endpoint?, peer: PeerAddress?, mediaPort: Int) {
        end()
        guard let factory, let receiver else { return }
        do {
            let host = try MediaHostSelection.choose(resolved: peer, endpoint: receiver)
            let made = try factory.makeStream(start, host: host, mediaPort: mediaPort)
            stream = made
            adaptation = StreamAdaptation(video: start.video)
            // Each stream judges its own decoder from scratch; only the hold-off carries over.
            overload = OverloadDetector(holdOffUntilMs: overload.holdOffUntilMs)
            running = Task { [inbound] in
                do {
                    try await made.run()
                } catch {
                    // A stream cancelled by `end()` ends with an error too; only failures count.
                    if !Task.isCancelled { inbound.yield(.mirroringFailed) }
                }
            }
            watching = Task { [inbound] in
                for await notice in made.notices where !Task.isCancelled { inbound.yield(notice.event) }
            }
        } catch {
            inbound.yield(.mirroringFailed)
        }
    }

    private func end() {
        running?.cancel()
        running = nil
        watching?.cancel()
        watching = nil
        stream = nil
        adaptation = nil
    }

    private func adapt(to report: ReceiverReport) {
        guard adaptation != nil else { return }
        if let video = adaptation?.apply(report) { inbound.yield(.reconfigureRequested(video)) }
        if overload.isOverloaded(after: report, atMs: clock.nowMs()) { inbound.yield(.pixelRateStepRequested) }
    }

    private func setBitrate(_ bitrate: Int) async {
        do {
            try await stream?.setBitrate(bitrate)
        } catch {
            inbound.yield(.mirroringFailed)
        }
    }
}

private extension StreamNotice {
    /// The session event that stands for this notice.
    var event: SenderEvent {
        switch self {
        case .audioFailed: return .audioFailed
        }
    }
}
