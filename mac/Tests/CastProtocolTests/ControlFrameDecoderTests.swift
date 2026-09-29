import Foundation
import Testing
import TestSupport
@testable import CastProtocol

/// Framing behaviour of `ControlFrameDecoder` (`docs/protocol.md` §2.1):
/// partial reads, several frames per chunk, and the length-header
/// boundary errors, driven by `control_frames.json`'s `stream_chunks` and
/// selected `cases`.
@Suite struct ControlFrameDecoderTests {
    static let vectors = try! GoldenVectors.load("control_frames")

    @Test(arguments: try! ControlFrameDecoderTests.loadStreamChunkCases())
    func decodesFramesAcrossPartialReads(_ streamCase: StreamChunkCase) throws {
        var decoder = ControlFrameDecoder()
        var decoded: [ControlMessage] = []
        for chunk in streamCase.chunks {
            for result in decoder.feed(chunk) {
                decoded.append(try result.get())
            }
        }

        #expect(decoded.map(\.wireName) == streamCase.expectedTypeNames)
    }

    @Test
    func feedTerminatesOnAStreamOfNothingButMalformedFrames() throws {
        // A pathological chunk made only of zero-length-field frames must
        // still make `feed(_:)` return in bounded time (proportional to
        // the chunk size), one .badLength failure per 4-byte frame, rather
        // than loop forever because a decoded frame failed to shrink the
        // internal buffer.
        let frameCount = 500
        let chunk = Data(repeating: 0, count: 4 * frameCount)

        var decoder = ControlFrameDecoder()
        let results = decoder.feed(chunk)

        #expect(results.count == frameCount)
        #expect(results.allSatisfy { if case .failure(.badLength) = $0 { return true } else { return false } })
    }

    @Test
    func declaredLengthZeroIsBadLength() throws {
        let vector = try #require(Self.vectors.first { $0.name.contains("declared length zero") })

        var decoder = ControlFrameDecoder()
        let results = decoder.feed(try vector.input.hexData("hex"))

        #expect(results.count == 1)
        if case .failure(let error) = results[0] {
            #expect(error == .badLength)
        } else {
            Issue.record("expected .failure(.badLength), got \(results[0])")
        }
    }

    @Test
    func declaredLengthOver65536IsOversize() throws {
        let vector = try #require(Self.vectors.first { $0.name.contains("exceeds the 65536 maximum") })

        var decoder = ControlFrameDecoder()
        let results = decoder.feed(try vector.input.hexData("hex"))

        #expect(results.count == 1)
        if case .failure(let error) = results[0] {
            #expect(error == .oversize)
        } else {
            Issue.record("expected .failure(.oversize), got \(results[0])")
        }
    }

    @Test
    func declaredLengthExactly65536IsAcceptedAsAPartialFrameNotAnError() throws {
        let vector = try #require(Self.vectors.first { $0.name.contains("exactly 65536 is the maximum") })

        var decoder = ControlFrameDecoder()
        let results = decoder.feed(try vector.input.hexData("hex"))

        // Only the 4-byte length is given; the decoder must wait for the
        // type byte and payload rather than raising bad_length/oversize.
        #expect(results.isEmpty)
    }

    @Test
    func trailingPartialFrameAfterACompleteOneYieldsOnlyTheComplete() throws {
        let vector = try #require(
            Self.streamChunkCase(named: "a complete frame followed by a trailing partial frame yields only the complete one")
        )

        var decoder = ControlFrameDecoder()
        var decoded: [ControlMessage] = []
        for chunk in vector.chunks {
            for result in decoder.feed(chunk) {
                decoded.append(try result.get())
            }
        }

        #expect(decoded.count == 1)
        #expect(decoded.first?.wireName == "PING")
    }

    // MARK: - stream_chunks vector loading

    struct StreamChunkCase: CustomTestStringConvertible, Sendable {
        let name: String
        let chunks: [Data]
        let expectedTypeNames: [String]

        var testDescription: String { name }
    }

    static func loadStreamChunkCases() throws -> [StreamChunkCase] {
        let url = RepoPaths.vectorsDirectory.appendingPathComponent("control_frames.json")
        let data = try Data(contentsOf: url)
        let root = try JSONDecoder().decode(RootFile.self, from: data)
        return try root.stream_chunks.cases.map { raw in
            let chunks = try raw.input.array("chunks").map { try $0.hexData() }
            let decodedTypes = try raw.expected.array("decoded").map { try $0.string("type") }
            return StreamChunkCase(name: raw.name, chunks: chunks, expectedTypeNames: decodedTypes)
        }
    }

    static func streamChunkCase(named name: String) -> StreamChunkCase? {
        try? loadStreamChunkCases().first { $0.name == name }
    }

    private struct RootFile: Decodable {
        let stream_chunks: StreamChunksSection
    }

    private struct StreamChunksSection: Decodable {
        let cases: [RawCase]
    }

    private struct RawCase: Decodable {
        let name: String
        let input: JSONValue
        let expected: JSONValue
    }
}
