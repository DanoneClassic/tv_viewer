import CastDomain
import CoreVideo
import Foundation
import VideoToolbox

/// `EncoderSettings` in VideoToolbox terms, kept apart from `VTH264Encoder` so the mapping is
/// unit-tested without encoding.
enum VTEncoderConfiguration {
    /// Asked for when the compression session is created.
    static func encoderSpecification(for settings: EncoderSettings) -> [CFString: Any] {
        [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: settings.lowLatencyRateControl]
    }

    /// Properties the stream depends on; the encoder fails to start without them.
    static func requiredProperties(for settings: EncoderSettings) -> [CFString: Any] {
        [
            kVTCompressionPropertyKey_RealTime: settings.realTime,
            kVTCompressionPropertyKey_AllowFrameReordering: settings.allowsFrameReordering,
            kVTCompressionPropertyKey_ProfileLevel: profileLevel(settings.profile),
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: settings.maxKeyframeIntervalSeconds,
            kVTCompressionPropertyKey_MaxKeyFrameInterval: settings.maxKeyframeIntervalFrames,
            kVTCompressionPropertyKey_AverageBitRate: settings.rateControl.averageBitrate,
        ]
    }

    /// Hints an encoder may not support in low-latency mode; a refusal is not an error.
    static func bestEffortProperties(for settings: EncoderSettings) -> [CFString: Any] {
        [
            kVTCompressionPropertyKey_ExpectedFrameRate: settings.expectedFrameRate,
            kVTCompressionPropertyKey_MaxFrameDelayCount: 0,
            kVTCompressionPropertyKey_ColorPrimaries: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kVTCompressionPropertyKey_TransferFunction: kCVImageBufferTransferFunction_ITU_R_709_2,
            kVTCompressionPropertyKey_YCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
        ].merging(peakCap(settings.rateControl)) { current, _ in current }
    }

    /// A bitrate change: the average is required, the peak cap is best effort (see `isBestEffort`).
    static func rateProperties(for rate: RateControl) -> [CFString: Any] {
        [kVTCompressionPropertyKey_AverageBitRate: rate.averageBitrate].merging(peakCap(rate)) { current, _ in current }
    }

    static func isBestEffort(_ key: CFString) -> Bool {
        key != kVTCompressionPropertyKey_AverageBitRate
    }

    static func frameProperties(forceKeyframe: Bool) -> [CFString: Any]? {
        forceKeyframe ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] : nil
    }

    /// VideoToolbox takes the limits as one flat array of alternating bytes and seconds.
    private static func peakCap(_ rate: RateControl) -> [CFString: Any] {
        let pairs = rate.dataRateLimits.flatMap { [Double($0.bytes), Double($0.windowMs) / 1_000] }
        return [kVTCompressionPropertyKey_DataRateLimits: pairs]
    }

    private static func profileLevel(_ profile: H264Profile) -> CFString {
        switch profile {
        case .constrainedHigh: kVTProfileLevel_H264_ConstrainedHigh_AutoLevel
        }
    }
}
