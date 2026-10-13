import Foundation

/// Carries out the session's mirroring effects: starts a stream from the factory on
/// `startMirroring`, cancels it on `stopMirroring`, and passes keyframe requests and bitrate
/// changes to it. A stream that fails, or cannot be built, is reported as `mirroringFailed`.
actor MirroringRunner {
    private let factory: (any MirroringFactory)?
    private let inbound: AsyncStream<SenderEvent>.Continuation
    private var stream: (any MirroringStream)?
    private var running: Task<Void, Never>?

    init(factory: (any MirroringFactory)?, inbound: AsyncStream<SenderEvent>.Continuation) {
        self.factory = factory
        self.inbound = inbound
    }

    /// `receiver` is the endpoint of the current control connection.
    func perform(_ effect: SenderEffect, receiver: Endpoint?) async {
        switch effect {
        case .startMirroring(let start, let mediaPort): begin(start, receiver: receiver, mediaPort: mediaPort)
        case .stopMirroring: end()
        case .forceKeyframe: await stream?.forceKeyframe()
        case .sendStreamReconfigure(let video): await setBitrate(video.bitrate)
        default: break
        }
    }

    private func begin(_ start: StreamStart, receiver: Endpoint?, mediaPort: Int) {
        end()
        guard let factory, let receiver else { return }
        do {
            let made = try factory.makeStream(start, receiver: receiver, mediaPort: mediaPort)
            stream = made
            running = Task { [inbound] in
                do {
                    try await made.run()
                } catch {
                    // A stream cancelled by `end()` ends with an error too; only failures count.
                    if !Task.isCancelled { inbound.yield(.mirroringFailed) }
                }
            }
        } catch {
            inbound.yield(.mirroringFailed)
        }
    }

    private func end() {
        running?.cancel()
        running = nil
        stream = nil
    }

    private func setBitrate(_ bitrate: Int) async {
        do {
            try await stream?.setBitrate(bitrate)
        } catch {
            inbound.yield(.mirroringFailed)
        }
    }
}
