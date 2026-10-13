import CastDomain
import Testing
@testable import CastInfrastructure

private let start = StreamStart(
    video: StreamConfig(
        codec: "h264", resolution: Resolution(width: 640, height: 360), fps: 30,
        bitrate: 2_000_000, maxBitrate: 2_000_000),
    audio: nil)

@Suite struct MacMirroringFactoryTests {
    @Test func buildsAScreenToUDPPipelineForAHost() throws {
        let stream = try MacMirroringFactory().makeStream(start, host: PeerAddress(host: "127.0.0.1"), mediaPort: 47801)

        #expect(stream is MirroringPipeline<PixelBufferImage>)
    }

    @Test func aMediaPortUDPCannotUseIsRefused() {
        #expect(throws: MediaDestinationError.invalidMediaPort(0)) {
            try MacMirroringFactory().makeStream(start, host: PeerAddress(host: "127.0.0.1"), mediaPort: 0)
        }
    }
}
