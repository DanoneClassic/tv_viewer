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

    @Test
    func concatenatesMultipleNamedExamplesBlocksUnderOneOutlineInOrderIgnoringCommentsAndTags() throws {
        let rows = try ExamplesTable.load(
            featureFile: fixtureURL("reassembly"),
            outline: "fragments arriving in any order"
        )

        #expect(rows.count == 5)
        #expect(rows.map { $0["arrivals"] } == ["0", "0,1,2", "2,0,1", "0,0,1", "0,2"])
        #expect(rows.last?["completed"] == "[]")
    }

    @Test
    func unescapesAPipeCharacterInsideACell() throws {
        let rows = try ExamplesTable.load(
            featureFile: fixtureURL("reassembly"),
            outline: "notes with an escaped pipe"
        )

        #expect(rows.first?["note"] == "a | b")
    }

    @Test
    func throwsADescriptiveErrorForARaggedRow() {
        #expect {
            _ = try ExamplesTable.load(
                featureFile: fixtureURL("ragged"),
                outline: "a scenario with a ragged row"
            )
        } throws: { error in
            let message = "\(error)"
            return message.contains("ragged") || message.lowercased().contains("column")
        }
    }

    @Test
    func throwsADescriptiveErrorWhenTheFeatureFileIsMissing() {
        let missing = fixtureURL("reassembly").deletingLastPathComponent()
            .appendingPathComponent("does-not-exist.feature")
        #expect {
            _ = try ExamplesTable.load(featureFile: missing, outline: "anything")
        } throws: { error in
            "\(error)".contains(missing.path)
        }
    }

    @Test
    func loadFeatureConvenienceResolvesUnderSpecsFeaturesDirectory() {
        // specs/features/ has no content yet (owned by another in-flight
        // task), so this only characterizes path resolution: it must fail
        // with a missing-file error, not a missing-outline error.
        #expect {
            _ = try ExamplesTable.load(feature: "receiver/frame_reassembly", outline: "anything")
        } throws: { error in
            guard case ExamplesTableError.featureFileNotFound(let url) = error else { return false }
            return url.path.hasSuffix("specs/features/receiver/frame_reassembly.feature")
        }
    }
}
