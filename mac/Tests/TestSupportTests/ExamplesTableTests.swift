import Foundation
import Testing
@testable import TestSupport

@Suite struct ExamplesTableTests {
    private func fixtureURL(_ name: String) -> URL {
        Bundle.module.url(forResource: name, withExtension: "feature", subdirectory: "Fixtures")!
    }

    @Test
    func parsesExamplesRowsOfANamedScenarioOutlineAsHeaderToCellDictionaries() throws {
        let rows = try ExamplesTable.load(
            featureFile: fixtureURL("reassembly"),
            outline: "notes with an escaped pipe"
        )

        #expect(rows.count == 2)
        #expect(rows[1]["note"] == "plain")
    }

    @Test
    func looksUpTheOutlineByExactTitle() throws {
        #expect(throws: (any Error).self) {
            _ = try ExamplesTable.load(
                featureFile: fixtureURL("reassembly"),
                outline: "fragments arriving"
            )
        }
    }

    @Test
    func throwsADescriptiveErrorWhenTheOutlineIsMissing() {
        #expect {
            _ = try ExamplesTable.load(
                featureFile: fixtureURL("reassembly"),
                outline: "no such outline"
            )
        } throws: { error in
            "\(error)".contains("no such outline")
        }
    }
}
