import Foundation
import Testing
@testable import TestSupport

@Suite struct GoldenVectorsTests {
    private func fixtureURL(_ name: String) -> URL {
        Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
    }

    @Test
    func loadsCasesWithNameAndInputAndExpected() throws {
        let cases = try GoldenVectors.load(url: fixtureURL("media_header"))

        #expect(cases.count == 2)
        #expect(cases[0].name == "video keyframe first fragment")
        #expect(try cases[0].input.int("stream") == 0)
        #expect(try cases[0].expected.string("hex") == "1003ff")
    }

    @Test
    func caseTestDescriptionIsItsName() throws {
        let cases = try GoldenVectors.load(url: fixtureURL("media_header"))
        #expect(cases[1].testDescription == "too short")
    }

    @Test
    func throwsADescriptiveErrorWhenTheVectorFileIsMissing() {
        let missing = fixtureURL("media_header").deletingLastPathComponent()
            .appendingPathComponent("does-not-exist.json")
        #expect {
            _ = try GoldenVectors.load(url: missing)
        } throws: { error in
            "\(error)".contains(missing.path)
        }
    }

    @Test
    func throwsADescriptiveErrorWhenTheVectorFileIsMalformed() {
        #expect(throws: (any Error).self) {
            _ = try GoldenVectors.load(url: fixtureURL("malformed"))
        }
    }
}

@Suite struct JSONValueTests {
    private func fixtureURL(_ name: String) -> URL {
        Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
    }

    private func cases() throws -> [GoldenCase] {
        try GoldenVectors.load(url: fixtureURL("media_header"))
    }

    @Test
    func readsIntStringBoolFields() throws {
        let input = try cases()[0].input
        #expect(try input.int("stream") == 0)
        #expect(try input.int("flags") == 3)
        #expect(try input.string("label") == "kf")
        #expect(try input.bool("keyframe") == true)
    }

    @Test
    func subscriptNavigatesIntoAnObjectField() throws {
        let input = try cases()[0].input
        #expect(input["stream"] == .number(0))
        #expect(input["missing"] == nil)
    }

    @Test
    func objectAndArrayAccessorsConvertSelf() throws {
        let expected = try cases()[0].expected
        let object = try expected.object()
        #expect(object["hex"] == .string("1003ff"))

        let arrayValue = JSONValue.array([.number(1), .number(2)])
        #expect(try arrayValue.array() == [.number(1), .number(2)])
    }

    @Test
    func hexBytesDecodesLowercaseHexIntoBytes() throws {
        let expected = try cases()[0].expected
        #expect(try expected.hexBytes("hex") == [0x10, 0x03, 0xFF])
    }

    @Test
    func hexBytesThrowsOnOddLength() throws {
        let value = JSONValue.object(["hex": .string("abc")])
        #expect {
            _ = try value.hexBytes("hex")
        } throws: { error in
            "\(error)".contains("hex")
        }
    }

    @Test
    func hexBytesThrowsOnInvalidCharacter() throws {
        let value = JSONValue.object(["hex": .string("zz")])
        #expect {
            _ = try value.hexBytes("hex")
        } throws: { error in
            "\(error)".contains("hex")
        }
    }

    @Test
    func throwsADescriptiveErrorWhenAKeyIsMissing() throws {
        let input = try cases()[0].input
        #expect {
            _ = try input.int("does-not-exist")
        } throws: { error in
            "\(error)".contains("does-not-exist")
        }
    }

    @Test
    func throwsADescriptiveErrorWhenTheTypeDoesNotMatch() throws {
        let input = try cases()[0].input
        #expect {
            _ = try input.int("label")
        } throws: { error in
            "\(error)".contains("label")
        }
    }
}
