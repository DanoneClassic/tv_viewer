import CastDomain
import CastProtocol
import Foundation

/// The `MirroringFactory` of this Mac: main-display capture (ScreenCaptureKit), H.264 encoding
/// (VideoToolbox) and UDP to the receiver, joined by the domain's `MirroringPipeline`. When the
/// stream offers PCM sound, the system audio rides along on a path of its own (`AudioPipeline`).
public struct MacMirroringFactory: MirroringFactory {
    private let display: PreferredCaptureDisplay?

    /// With `display`, the capture follows the display chosen in the settings; without it, the main one.
    public init(display: PreferredCaptureDisplay? = nil) {
        self.display = display
    }

    public func makeStream(_ start: StreamStart, host: PeerAddress, mediaPort: Int) throws -> any MirroringStream {
        let destination = try MediaDestination(host: host, mediaPort: mediaPort)
        let encoder = try VTH264Encoder(settings: EncoderSettings(for: start.video))
        let sender = UDPMediaSender(host: destination.host.networkHost, port: destination.port)
        let video = MirroringPipeline<PixelBufferImage>(
            source: SCKScreenSource(),
            encoder: encoder,
            packetizer: H264VideoPacketizer(),
            sender: sender,
            capture: CaptureConfiguration(for: start.video, displayId: display?.captureDisplayId(), fit: start.fit),
            bitrate: start.video.bitrate,
            clock: SystemClock())
        guard let audio = start.audio.flatMap(Self.supported) else { return video }
        return AudioMirroringStream(
            video: video,
            audio: AudioPipeline(
                source: SCKAudioSource(), packetizer: PCMAudioPacketizer(), sender: sender,
                capture: AudioCaptureConfiguration(for: audio)))
    }

    /// The audio path produces 48 kHz stereo PCM (docs/protocol.md §3.3) and nothing else.
    private static func supported(_ audio: CastDomain.AudioConfig) -> CastDomain.AudioConfig? {
        let matches = audio.codec == "pcm" && audio.sampleRate == AudioPacketizer.sampleRate
            && audio.channels == AudioPacketizer.channels
        return matches ? audio : nil
    }
}
