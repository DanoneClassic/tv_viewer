import CastDomain
import Testing
@testable import CastInfrastructure

private let video = StreamConfig(
    codec: "h264", resolution: Resolution(width: 640, height: 360), fps: 30,
    bitrate: 2_000_000, maxBitrate: 2_000_000)

private let start = StreamStart(video: video, audio: nil)

private func streamStart(audio: AudioConfig) -> StreamStart {
    StreamStart(video: video, audio: audio)
}

@Suite(.serialized) struct MacMirroringFactoryTests {
    @Test func buildsAScreenToUDPPipelineForAHost() throws {
        let stream = try MacMirroringFactory().makeStream(start, host: PeerAddress(host: "127.0.0.1"), mediaPort: 47801)

        #expect(stream is MirroringPipeline<PixelBufferImage>)
    }

    @Test func aStreamWithPcmSoundAlsoCarriesTheSystemAudio() throws {
        let pcm = AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2)

        let stream = try MacMirroringFactory().makeStream(
            streamStart(audio: pcm), host: PeerAddress(host: "127.0.0.1"), mediaPort: 47801)

        #expect(stream is AudioMirroringStream)
    }

    /// The audio path produces 48 kHz stereo PCM and nothing else; any other request stays a picture.
    @Test(arguments: [
        AudioConfig(codec: "opus", sampleRate: 48_000, channels: 2),
        AudioConfig(codec: "pcm", sampleRate: 44_100, channels: 2),
        AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 1),
    ])
    func soundTheAudioPathCannotProduceIsLeftOut(audio: AudioConfig) throws {
        let stream = try MacMirroringFactory().makeStream(
            streamStart(audio: audio), host: PeerAddress(host: "127.0.0.1"), mediaPort: 47801)

        #expect(stream is MirroringPipeline<PixelBufferImage>)
    }

    @Test func aMediaPortUDPCannotUseIsRefused() {
        #expect(throws: MediaDestinationError.invalidMediaPort(0)) {
            try MacMirroringFactory().makeStream(start, host: PeerAddress(host: "127.0.0.1"), mediaPort: 0)
        }
    }
}
