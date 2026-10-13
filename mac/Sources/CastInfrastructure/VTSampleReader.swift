import CastDomain
import CoreMedia
import Foundation

/// Reads an encoded H.264 sample buffer from VideoToolbox into the domain's `EncodedFrame`.
enum VTSampleReader {
    enum Failure: Error, Equatable {
        case noData
        case noFormat
        case parameterSets(OSStatus)
    }

    static func encodedFrame(from sample: CMSampleBuffer) throws -> EncodedFrame {
        guard let block = CMSampleBufferGetDataBuffer(sample) else { throw Failure.noData }
        guard let format = CMSampleBufferGetFormatDescription(sample) else { throw Failure.noFormat }
        let keyframe = isKeyframe(sample)
        let layout = try parameterSets(of: format)
        let time = CMSampleBufferGetPresentationTimeStamp(sample)
        return EncodedFrame(
            data: try bytes(of: block),
            nalLengthSize: layout.nalLengthSize,
            isKeyframe: keyframe,
            parameterSets: keyframe ? layout.sets : [],
            presentationTimeUs: PresentationTime.microseconds(value: time.value, timescale: time.timescale) ?? 0)
    }

    /// A sample is a sync sample (IDR) unless it is marked NotSync.
    static func isKeyframe(_ sample: CMSampleBuffer) -> Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[String: Any]],
              let first = attachments.first else { return true }
        return (first[kCMSampleAttachmentKey_NotSync as String] as? Bool) != true
    }

    private static func bytes(of block: CMBlockBuffer) throws -> Data {
        let length = CMBlockBufferGetDataLength(block)
        var data = Data(count: length)
        let status = data.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let base = buffer.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
            return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
        }
        guard status == noErr else { throw Failure.noData }
        return data
    }

    /// SPS and PPS in order, plus the NAL length prefix size, from the H.264 format description.
    private static func parameterSets(of format: CMFormatDescription) throws -> (sets: [Data], nalLengthSize: Int) {
        var count = 0
        var nalLengthSize: Int32 = 0
        let status = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            format, parameterSetIndex: 0, parameterSetPointerOut: nil, parameterSetSizeOut: nil,
            parameterSetCountOut: &count, nalUnitHeaderLengthOut: &nalLengthSize)
        guard status == noErr else { throw Failure.parameterSets(status) }
        let sets = try (0..<count).map { try parameterSet(at: $0, of: format) }
        return (sets, Int(nalLengthSize))
    }

    private static func parameterSet(at index: Int, of format: CMFormatDescription) throws -> Data {
        var pointer: UnsafePointer<UInt8>?
        var size = 0
        let status = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            format, parameterSetIndex: index, parameterSetPointerOut: &pointer, parameterSetSizeOut: &size,
            parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
        guard status == noErr, let pointer else { throw Failure.parameterSets(status) }
        return Data(bytes: pointer, count: size)
    }
}
