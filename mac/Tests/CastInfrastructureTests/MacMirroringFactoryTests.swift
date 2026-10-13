import CastDomain
import Testing
@testable import CastInfrastructure

private let start = StreamStart(
    video: StreamConfig(
        codec: "h264", resolution: Resolution(width: 640, height: 360), fps: 30,
        bitrate: 2_000_000, maxBitrate: 2_000_000),
    audio: nil)

@Suite struct MacMirroringFactoryTests {
    @Test func buildsAScreenToUDPPipelineForAHostReceiver() throws {
        let stream = try MacMirroringFactory().makeStream(
            start, receiver: .hostPort(host: "127.0.0.1", port: 47800), mediaPort: 47801)

        #expect(stream is MirroringPipeline<PixelBufferImage>)
    }

    @Test func aReceiverKnownOnlyByServiceNameCannotBeStreamedTo() {
        #expect(throws: MediaDestinationError.receiverNotResolved) {
            try MacMirroringFactory().makeStream(start, receiver: .service(name: "Living Room TV"), mediaPort: 47801)
        }
    }
}
