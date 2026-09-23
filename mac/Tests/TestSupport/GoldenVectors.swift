import Foundation
import Testing

/// A single case from a `specs/vectors/*.json` golden vector file.
public struct GoldenCase: Sendable, Equatable, CustomTestStringConvertible {
    public let name: String
    public let input: JSONValue
    public let expected: JSONValue

    public var testDescription: String { name }
}

/// Errors thrown while loading a `specs/vectors/*.json` golden vector file.
public enum GoldenVectorsError: Error, CustomStringConvertible, Equatable {
    case vectorFileNotFound(URL)
    case malformedVectorFile(URL, reason: String)

    public var description: String {
        switch self {
        case .vectorFileNotFound(let url):
            return "GoldenVectors: vector file not found at \(url.path)"
        case .malformedVectorFile(let url, let reason):
            return "GoldenVectors: malformed vector file at \(url.path): \(reason)"
        }
    }

    public static func == (lhs: GoldenVectorsError, rhs: GoldenVectorsError) -> Bool {
        switch (lhs, rhs) {
        case (.vectorFileNotFound(let l), .vectorFileNotFound(let r)):
            return l == r
        case (.malformedVectorFile(let lu, let lr), .malformedVectorFile(let ru, let rr)):
            return lu == ru && lr == rr
        default:
            return false
        }
    }
}

/// Loads golden wire vectors shared with the TV side, from
/// `specs/vectors/<name>.json` (schema: `{description, cases: [{name,
/// input, expected}]}`). See `.claude/skills/gherkin-specs`.
public enum GoldenVectors {
    private struct VectorFile: Decodable {
        let description: String
        let cases: [VectorCase]
    }

    private struct VectorCase: Decodable {
        let name: String
        let input: JSONValue
        let expected: JSONValue
    }

    /// Loads `specs/vectors/<name>.json` (relative to the repo root).
    public static func load(_ name: String) throws -> [GoldenCase] {
        try load(url: RepoPaths.vectorsDirectory.appendingPathComponent(name + ".json"))
    }

    /// Loads a vector file from an explicit URL.
    public static func load(url: URL) throws -> [GoldenCase] {
        guard let data = try? Data(contentsOf: url) else {
            throw GoldenVectorsError.vectorFileNotFound(url)
        }
        let file: VectorFile
        do {
            file = try JSONDecoder().decode(VectorFile.self, from: data)
        } catch {
            throw GoldenVectorsError.malformedVectorFile(url, reason: String(describing: error))
        }
        return file.cases.map { GoldenCase(name: $0.name, input: $0.input, expected: $0.expected) }
    }
}
