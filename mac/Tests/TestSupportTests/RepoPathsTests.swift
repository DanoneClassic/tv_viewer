import Foundation
import Testing
@testable import TestSupport

@Suite struct RepoPathsTests {
    @Test
    func locatesRepoRootContainingCLAUDEMarkdownAndSpecsDirectory() {
        let root = RepoPaths.root
        let fm = FileManager.default
        #expect(fm.fileExists(atPath: root.appendingPathComponent("CLAUDE.md").path))
        var isDirectory: ObjCBool = false
        #expect(fm.fileExists(atPath: root.appendingPathComponent("specs").path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
    }

    @Test
    func exposesSpecsFeaturesAndVectorsDirectoriesUnderSpecs() {
        let root = RepoPaths.root
        #expect(RepoPaths.specsDirectory == root.appendingPathComponent("specs"))
        #expect(RepoPaths.featuresDirectory == root.appendingPathComponent("specs/features"))
        #expect(RepoPaths.vectorsDirectory == root.appendingPathComponent("specs/vectors"))
    }
}
