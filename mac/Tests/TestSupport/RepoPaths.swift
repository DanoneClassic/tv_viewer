import Foundation

/// Locates paths in the TV Cast repository from the source file's own
/// location, so tests work regardless of the current working directory
/// the test runner was launched from.
public enum RepoPaths {
    /// The repository root: the nearest ancestor of this source file that
    /// contains both `specs/` and `CLAUDE.md`.
    public static let root: URL = locateRoot(from: URL(fileURLWithPath: #filePath))

    /// `specs/` under the repository root.
    public static var specsDirectory: URL {
        root.appendingPathComponent("specs")
    }

    /// `specs/features/` under the repository root.
    public static var featuresDirectory: URL {
        specsDirectory.appendingPathComponent("features")
    }

    /// `specs/vectors/` under the repository root.
    public static var vectorsDirectory: URL {
        specsDirectory.appendingPathComponent("vectors")
    }

    private static func locateRoot(from file: URL) -> URL {
        let fm = FileManager.default
        var candidate = file.deletingLastPathComponent()
        while true {
            let hasClaudeMarkdown = fm.fileExists(atPath: candidate.appendingPathComponent("CLAUDE.md").path)
            var isDirectory: ObjCBool = false
            let hasSpecs = fm.fileExists(atPath: candidate.appendingPathComponent("specs").path, isDirectory: &isDirectory) && isDirectory.boolValue
            if hasClaudeMarkdown && hasSpecs {
                return candidate
            }
            let parent = candidate.deletingLastPathComponent()
            precondition(parent != candidate, "RepoPaths: reached filesystem root without finding CLAUDE.md and specs/ above \(file.path)")
            candidate = parent
        }
    }
}
