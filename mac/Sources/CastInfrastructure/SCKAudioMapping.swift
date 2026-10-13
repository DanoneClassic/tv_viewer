import CastDomain
import CoreAudio
import CoreMedia
import Foundation
import ScreenCaptureKit

/// Translations between the domain's audio vocabulary and ScreenCaptureKit, kept apart from
/// `SCKAudioSource` so they are unit-tested without the Screen Recording permission.
enum SCKAudioMapping {
    static func streamConfiguration(for capture: AudioCaptureConfiguration) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.sampleRate = capture.sampleRate
        configuration.channelCount = capture.channels
        configuration.excludesCurrentProcessAudio = capture.excludesCurrentProcessAudio
        // ScreenCaptureKit needs a display to filter, and always produces a picture with it: the
        // smallest and slowest one, which nobody reads. The screen is captured by its own stream.
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.showsCursor = false
        return configuration
    }

    /// The audio to send, or nil when the sample is not 32-bit float PCM, has no time or cannot be read.
    static func capturedAudio(from sample: CMSampleBuffer, channelCount: Int) -> CapturedAudio? {
        guard let format = CMSampleBufferGetFormatDescription(sample),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              description.mFormatID == kAudioFormatLinearPCM,
              description.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              description.mBitsPerChannel == 32 else { return nil }
        let time = CMSampleBufferGetPresentationTimeStamp(sample)
        guard let micros = PresentationTime.microseconds(value: time.value, timescale: time.timescale),
              let buffers = floatBuffers(of: sample) else { return nil }
        let interleaved = description.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        return CapturedAudio(
            channels: PlanarAudio.channels(from: buffers, interleaved: interleaved, channelCount: channelCount),
            presentationTimeUs: micros)
    }

    /// A copy of every AudioBuffer of the sample as floats.
    private static func floatBuffers(of sample: CMSampleBuffer) -> [[Float]]? {
        var listSize = 0
        guard CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sample, bufferListSizeNeededOut: &listSize, bufferListOut: nil, bufferListSize: 0,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil) == noErr
        else { return nil }
        let memory = UnsafeMutableRawPointer.allocate(byteCount: listSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { memory.deallocate() }
        let list = memory.bindMemory(to: AudioBufferList.self, capacity: 1)
        var block: CMBlockBuffer?
        guard CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sample, bufferListSizeNeededOut: nil, bufferListOut: list, bufferListSize: listSize,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: &block) == noErr
        else { return nil }
        // The block buffer owns the samples the list points into.
        return withExtendedLifetime(block) {
            UnsafeMutableAudioBufferListPointer(list).map { buffer -> [Float] in
                guard let data = buffer.mData else { return [] }
                let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count))
            }
        }
    }
}
