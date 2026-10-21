import CastDomain
import Foundation
import Testing
import VideoToolbox
@testable import CastInfrastructure

private let settings = EncoderSettings(
    for: StreamConfig(
        codec: "h264", resolution: Resolution(width: 1920, height: 1080), fps: 60,
        bitrate: 12_000_000, maxBitrate: 12_000_000))

private func value(_ properties: [CFString: Any], _ key: CFString) -> Any? {
    properties[key]
}

@Suite struct VTEncoderConfigurationTests {
    @Test func theEncoderIsAskedForLowLatencyRateControl() {
        let specification = VTEncoderConfiguration.encoderSpecification(for: settings)

        #expect(value(specification, kVTVideoEncoderSpecification_EnableLowLatencyRateControl) as? Bool == true)
    }

    @Test func encodesInRealTimeWithoutReorderingInTheConstrainedHighProfile() {
        let properties = VTEncoderConfiguration.requiredProperties(for: settings)

        #expect(value(properties, kVTCompressionPropertyKey_RealTime) as? Bool == true)
        #expect(value(properties, kVTCompressionPropertyKey_AllowFrameReordering) as? Bool == false)
        #expect(value(properties, kVTCompressionPropertyKey_ProfileLevel) as? String
                == kVTProfileLevel_H264_ConstrainedHigh_AutoLevel as String)
    }

    @Test func aKeyframeComesEverySixtySecondsAtTheLatest() {
        let properties = VTEncoderConfiguration.requiredProperties(for: settings)

        #expect(value(properties, kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration) as? Int == 60)
        #expect(value(properties, kVTCompressionPropertyKey_MaxKeyFrameInterval) as? Int == 3_600)
    }

    @Test func startsAtTheSettingsBitrate() {
        let properties = VTEncoderConfiguration.requiredProperties(for: settings)

        #expect(value(properties, kVTCompressionPropertyKey_AverageBitRate) as? Int == 12_000_000)
    }

    @Test func hintsTheFrameRateAndAsksForNoFrameDelay() {
        let properties = VTEncoderConfiguration.bestEffortProperties(for: settings)

        #expect(value(properties, kVTCompressionPropertyKey_ExpectedFrameRate) as? Int == 60)
        #expect(value(properties, kVTCompressionPropertyKey_MaxFrameDelayCount) as? Int == 0)
    }

    /// VideoToolbox takes the limits as alternating bytes / seconds: per second and per 100 ms.
    @Test func capsPeaksWhereTheEncoderSupportsIt() {
        let properties = VTEncoderConfiguration.bestEffortProperties(for: settings)

        #expect(value(properties, kVTCompressionPropertyKey_DataRateLimits) as? [Double] == [2_250_000, 1, 300_000, 0.1])
    }

    @Test func tagsTheStreamAsBT709() {
        let properties = VTEncoderConfiguration.bestEffortProperties(for: settings)

        #expect(value(properties, kVTCompressionPropertyKey_ColorPrimaries) as? String
                == kCVImageBufferColorPrimaries_ITU_R_709_2 as String)
        #expect(value(properties, kVTCompressionPropertyKey_TransferFunction) as? String
                == kCVImageBufferTransferFunction_ITU_R_709_2 as String)
        #expect(value(properties, kVTCompressionPropertyKey_YCbCrMatrix) as? String
                == kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String)
    }

    @Test(arguments: [(2_000_000, 375_000.0, 50_000.0), (12_000_000, 2_250_000, 300_000)])
    func aBitrateChangeSetsTheAverageAndThePeakCaps(bitrate: Int, perSecond: Double, per100Ms: Double) {
        let properties = VTEncoderConfiguration.rateProperties(for: RateControl(bitrate: bitrate))

        #expect(value(properties, kVTCompressionPropertyKey_AverageBitRate) as? Int == bitrate)
        #expect(value(properties, kVTCompressionPropertyKey_DataRateLimits) as? [Double] == [perSecond, 1, per100Ms, 0.1])
    }

    @Test func onlyAForcedFrameCarriesFrameProperties() {
        let forced = VTEncoderConfiguration.frameProperties(forceKeyframe: true)

        #expect(forced.flatMap { value($0, kVTEncodeFrameOptionKey_ForceKeyFrame) as? Bool } == true)
        #expect(VTEncoderConfiguration.frameProperties(forceKeyframe: false) == nil)
    }
}
