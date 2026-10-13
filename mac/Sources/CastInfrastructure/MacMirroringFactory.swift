import CastDomain
import Foundation

/// The `MirroringFactory` of this Mac: main-display capture (ScreenCaptureKit), H.264 encoding
/// (VideoToolbox) and UDP to the receiver, joined by the domain's `MirroringPipeline`.
public struct MacMirroringFactory: MirroringFactory {
    public init() {}

    public func makeStream(_ start: StreamStart, host: PeerAddress, mediaPort: Int) throws -> any MirroringStream {
        let destination = try MediaDestination(host: host, mediaPort: mediaPort)
        let encoder = try VTH264Encoder(settings: EncoderSettings(for: start.video))
        return MirroringPipeline<PixelBufferImage>(
            source: SCKScreenSource(),
            encoder: encoder,
            packetizer: H264VideoPacketizer(),
            sender: UDPMediaSender(host: destination.host.networkHost, port: destination.port),
            capture: CaptureConfiguration(for: start.video),
            bitrate: start.video.bitrate)
    }
}
