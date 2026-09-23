import Foundation
import Testing
@testable import TestSupport

@Suite struct ExampleRowTests {
    private func fixtureURL(_ name: String) -> URL {
        Bundle.module.url(forResource: name, withExtension: "feature", subdirectory: "Fixtures")!
    }

    private func typedRows() throws -> [ExampleRow] {
        try ExamplesTable.load(featureFile: fixtureURL("typed_rows"), outline: "typed fields")
    }

    @Test
    func readsAPlainStringField() throws {
        let row = try typedRows()[0]
        #expect(try row.string("name") == "alpha")
    }

    @Test
    func throwsWhenAStringFieldIsMissing() throws {
        let row = try typedRows()[0]
        #expect(throws: (any Error).self) {
            _ = try row.string("does-not-exist")
        }
    }

    @Test
    func parsesAnIntField() throws {
        let rows = try typedRows()
        #expect(try rows[0].int("retries") == 0)
        #expect(try rows[1].int("retries") == 3)
    }

    @Test
    func throwsADescriptiveErrorWhenAnIntFieldIsNotAnInteger() throws {
        let row = try typedRows()[0]
        #expect {
            _ = try row.int("name")
        } throws: { error in
            "\(error)".contains("name")
        }
    }

    @Test
    func parsesABoolField() throws {
        let rows = try typedRows()
        #expect(try rows[0].bool("enabled") == true)
        #expect(try rows[1].bool("enabled") == false)
    }

    @Test
    func throwsADescriptiveErrorWhenABoolFieldIsNotTrueOrFalse() throws {
        let row = try typedRows()[0]
        #expect {
            _ = try row.bool("retries")
        } throws: { error in
            "\(error)".contains("retries")
        }
    }

    @Test
    func parsesAnEmptyBracketIntListAsAnEmptyArray() throws {
        let row = try typedRows()[0]
        #expect(try row.intList("tags") == [])
    }

    @Test
    func parsesABracketedIntListField() throws {
        let row = try typedRows()[1]
        #expect(try row.intList("tags") == [1, 2])
    }

    @Test
    func parsesABareCommaSeparatedIntListField() throws {
        let rows = try ExamplesTable.load(
            featureFile: fixtureURL("reassembly"),
            outline: "fragments arriving in any order"
        )
        #expect(try rows[1].intList("arrivals") == [0, 1, 2])
        #expect(try rows[2].intList("arrivals") == [2, 0, 1])
    }

    @Test
    func throwsADescriptiveErrorWhenAnIntListFieldIsMalformed() throws {
        let row = try typedRows()[0]
        #expect {
            _ = try row.intList("name")
        } throws: { error in
            "\(error)".contains("name")
        }
    }
}
