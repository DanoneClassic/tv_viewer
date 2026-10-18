import Foundation

/// The adaptive side of one running stream (docs/protocol.md §5.1): receiver reports go in, and
/// whenever the AIMD controller changes the bitrate the new video settings come out, ready for
/// STREAM_RECONFIGURE and the encoder. Everything but the bitrate stays as negotiated.
public struct StreamAdaptation: Sendable, Equatable {
    public private(set) var video: StreamConfig
    private var controller: BitrateController

    public init(video: StreamConfig) {
        self.video = video
        self.controller = BitrateController(bitrate: video.bitrate, maxBitrate: video.maxBitrate)
    }

    /// The reconfigured video when `report` changed the bitrate, nil otherwise.
    @discardableResult
    public mutating func apply(_ report: ReceiverReport) -> StreamConfig? {
        guard let bitrate = controller.handle(report) else { return nil }
        video = StreamConfig(
            codec: video.codec, resolution: video.resolution, fps: video.fps, bitrate: bitrate, maxBitrate: video.maxBitrate)
        return video
    }
}

/// Tells when the receiver cannot keep up with the stream's pixel rate (docs/protocol.md §5.1
/// "Pixel-rate adaptation"): it declines frames in 3 of the last 5 reports, or it decodes at least
/// twice as slowly as its best this stream for 3 reports in a row. After an overload the window
/// starts again and no further overload is reported for 10 s.
public struct OverloadDetector: Sendable, Equatable {
    static let window = 5
    static let lateReportsForOverload = 3
    static let slowReportsForOverload = 3
    static let holdOffMs: Int64 = 10_000

    /// Before this time no overload is reported (the reports still count).
    public private(set) var holdOffUntilMs: Int64
    private var lateFlags: [Bool] = []
    private var slowStreak = 0
    private var bestDecodeMs: Int?

    public init(holdOffUntilMs: Int64 = .min) {
        self.holdOffUntilMs = holdOffUntilMs
    }

    public mutating func isOverloaded(after report: ReceiverReport, atMs now: Int64) -> Bool {
        record(report)
        guard now >= holdOffUntilMs, struggles else { return false }
        lateFlags = []
        slowStreak = 0
        holdOffUntilMs = now + Self.holdOffMs
        return true
    }

    private var struggles: Bool {
        lateFlags.filter { $0 }.count >= Self.lateReportsForOverload || slowStreak >= Self.slowReportsForOverload
    }

    private mutating func record(_ report: ReceiverReport) {
        lateFlags = Array((lateFlags + [report.lateFrames > 0]).suffix(Self.window))
        if report.received > 0, report.decodeMs > 0 { bestDecodeMs = min(bestDecodeMs ?? report.decodeMs, report.decodeMs) }
        slowStreak = isSlow(report.decodeMs) ? slowStreak + 1 : 0
    }

    private func isSlow(_ decodeMs: Int) -> Bool {
        guard let bestDecodeMs, decodeMs > 0 else { return false }
        return decodeMs >= 2 * bestDecodeMs
    }
}
