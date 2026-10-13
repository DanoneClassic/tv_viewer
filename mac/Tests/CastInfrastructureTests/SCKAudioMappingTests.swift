import CastDomain
import CoreAudio
import CoreMedia
import Foundation
import ScreenCaptureKit
import Testing
@testable import CastInfrastructure

private let pcm = AudioCaptureConfiguration(for: AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2))

/// An audio sample buffer as ScreenCaptureKit hands it out: Float32, 48 kHz, one plane per channel in
/// one block buffer (or one interleaved plane), with a presentation time.
func audioSample(
    channels: [[Float]], interleaved: Bool = false, pts: CMTime = CMTime(value: 3, timescale: 2)
) throws -> CMSampleBuffer {
    let frames = channels[0].count
    let bytesPerFrame = UInt32(MemoryLayout<Float>.size * (interleaved ? channels.count : 1))
    var description = AudioStreamBasicDescription(
        mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
            | (interleaved ? 0 : kAudioFormatFlagIsNonInterleaved),
        mBytesPerPacket: bytesPerFrame, mFramesPerPacket: 1, mBytesPerFrame: bytesPerFrame,
        mChannelsPerFrame: UInt32(channels.count), mBitsPerChannel: 32, mReserved: 0)
    var format: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(
        allocator: kCFAllocatorDefault, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0,
        magicCookie: nil, extensions: nil, formatDescriptionOut: &format)

    let samples: [Float] = interleaved
        ? (0..<frames).flatMap { frame in channels.map { $0[frame] } }
        : channels.flatMap { $0 }
    let byteCount = samples.count * MemoryLayout<Float>.size
    var block: CMBlockBuffer?
    CMBlockBufferCreateWithMemoryBlock(
        allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault,
        customBlockSource: nil, offsetToData: 0, dataLength: byteCount, flags: kCMBlockBufferAssureMemoryNowFlag,
        blockBufferOut: &block)
    let data = try #require(block)
    samples.withUnsafeBytes { bytes in
        _ = CMBlockBufferReplaceDataBytes(
            with: bytes.baseAddress!, blockBuffer: data, offsetIntoDestination: 0, dataLength: byteCount)
    }
    var sample: CMSampleBuffer?
    if pts.isValid {
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: data, formatDescription: try #require(format),
            sampleCount: frames, presentationTimeStamp: pts, packetDescriptions: nil, sampleBufferOut: &sample)
    } else {
        // CoreMedia refuses an invalid time in the audio convenience initializer; explicit timing info allows it.
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sampleSize = Int(bytesPerFrame)
        CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault, dataBuffer: data, formatDescription: try #require(format),
            sampleCount: frames, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize, sampleBufferOut: &sample)
    }
    return try #require(sample)
}

@Suite struct SCKAudioMappingTests {
    @Test func streamConfigurationCapturesSystemAudioAt48kHzStereoWithoutTheAppsOwnSounds() {
        let configuration = SCKAudioMapping.streamConfiguration(for: pcm)

        #expect(configuration.capturesAudio)
        #expect(configuration.sampleRate == 48_000)
        #expect(configuration.channelCount == 2)
        #expect(configuration.excludesCurrentProcessAudio)
    }

    /// The audio stream is a separate SCStream (so audio never waits behind video); its picture is
    /// the smallest and slowest ScreenCaptureKit accepts, with no cursor.
    @Test func streamConfigurationKeepsTheUnusedPictureTiny() {
        let configuration = SCKAudioMapping.streamConfiguration(for: pcm)

        #expect(configuration.width == 2)
        #expect(configuration.height == 2)
        #expect(configuration.minimumFrameInterval == CMTime(value: 1, timescale: 1))
        #expect(!configuration.showsCursor)
    }

    @Test func aPlanarSampleBecomesChannelsWithTheTimeInMicroseconds() throws {
        let sample = try audioSample(channels: [[0.1, 0.2, 0.3], [-0.1, -0.2, -0.3]])

        let audio = try #require(SCKAudioMapping.capturedAudio(from: sample, channelCount: 2))

        #expect(audio.channels == [[0.1, 0.2, 0.3], [-0.1, -0.2, -0.3]])
        #expect(audio.presentationTimeUs == 1_500_000)
    }

    @Test func anInterleavedSampleIsSplitIntoChannels() throws {
        let sample = try audioSample(channels: [[0.1, 0.2], [-0.1, -0.2]], interleaved: true)

        let audio = try #require(SCKAudioMapping.capturedAudio(from: sample, channelCount: 2))

        #expect(audio.channels == [[0.1, 0.2], [-0.1, -0.2]])
    }

    @Test func aSampleWithoutATimeCarriesNoAudio() throws {
        let sample = try audioSample(channels: [[0.1], [0.1]], pts: .invalid)

        #expect(SCKAudioMapping.capturedAudio(from: sample, channelCount: 2) == nil)
    }

    /// A screen sample is not audio, whatever its type says.
    @Test func aSampleWithoutAudioFormatCarriesNoAudio() throws {
        let sample = try screenSample(status: .complete)

        #expect(SCKAudioMapping.capturedAudio(from: sample, channelCount: 2) == nil)
    }
}
