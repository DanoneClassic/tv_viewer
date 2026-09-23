import Foundation

/// A single Gherkin `Examples:` row, keyed by its column header.
public typealias ExampleRow = [String: String]

/// Errors thrown while loading or parsing an `Examples:` table.
public enum ExamplesTableError: Error, CustomStringConvertible, Equatable {
    case featureFileNotFound(URL)
    case outlineNotFound(title: String, file: URL?)
    case raggedRow(outline: String, lineNumber: Int, expectedColumns: Int, foundColumns: Int, line: String)

    public var description: String {
        switch self {
        case .featureFileNotFound(let url):
            return "ExamplesTable: feature file not found at \(url.path)"
        case .outlineNotFound(let title, let file):
            let where_ = file.map { " in \($0.path)" } ?? ""
            return "ExamplesTable: no Scenario Outline titled '\(title)'\(where_)"
        case .raggedRow(let outline, let lineNumber, let expected, let found, let line):
            return "ExamplesTable: ragged row at line \(lineNumber) in outline '\(outline)' "
                + "(expected \(expected) columns, found \(found)): \(line)"
        }
    }
}

/// Loads the `Examples:` table of a named `Scenario Outline` from a Gherkin
/// `.feature` file, so a Swift `@Test(arguments:)` can run the same rows the
/// TV side executes with Cucumber-JVM. See `.claude/skills/gherkin-specs`.
public enum ExamplesTable {
    /// Loads `specs/features/<feature>.feature` (relative to the repo root)
    /// and returns the Examples rows of `outline`.
    public static func load(feature: String, outline: String) throws -> [ExampleRow] {
        let url = RepoPaths.featuresDirectory.appendingPathComponent(feature + ".feature")
        return try load(featureFile: url, outline: outline)
    }

    /// Loads a `.feature` file from an explicit URL and returns the
    /// Examples rows of `outline`.
    public static func load(featureFile: URL, outline: String) throws -> [ExampleRow] {
        guard let contents = try? String(contentsOf: featureFile, encoding: .utf8) else {
            throw ExamplesTableError.featureFileNotFound(featureFile)
        }
        return try parse(contents, outline: outline, source: featureFile)
    }

    /// Parses feature file contents already in memory and returns the
    /// Examples rows of `outline`.
    public static func parse(_ contents: String, outline: String, source: URL? = nil) throws -> [ExampleRow] {
        let lines = contents.components(separatedBy: .newlines)
        let blockKeywords = ["Scenario Outline:", "Scenario:", "Rule:", "Feature:"]

        func isBlockBoundary(_ trimmed: String) -> Bool {
            blockKeywords.contains { trimmed.hasPrefix($0) }
        }

        // Find every "Scenario Outline:" line and the title that follows it.
        var outlineStarts: [(index: Int, title: String)] = []
        for (index, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Scenario Outline:") {
                let title = String(trimmed.dropFirst("Scenario Outline:".count))
                    .trimmingCharacters(in: .whitespaces)
                outlineStarts.append((index, title))
            }
        }

        guard let match = outlineStarts.first(where: { $0.title == outline }) else {
            throw ExamplesTableError.outlineNotFound(title: outline, file: source)
        }

        // The outline's body runs until the next top-level Gherkin keyword
        // (another outline, a plain scenario, a new Rule, or EOF).
        var blockEnd = lines.count
        for index in (match.index + 1)..<lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if isBlockBoundary(trimmed) {
                blockEnd = index
                break
            }
        }
        let body = Array(lines[(match.index + 1)..<blockEnd])

        // Within the body, find every "Examples:" section and its rows.
        var exampleStarts: [Int] = []
        for (index, rawLine) in body.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Examples:") {
                exampleStarts.append(index)
            }
        }

        var rows: [ExampleRow] = []
        for (blockNumber, start) in exampleStarts.enumerated() {
            let end = blockNumber + 1 < exampleStarts.count ? exampleStarts[blockNumber + 1] : body.count
            let sectionLines = Array(body[(start + 1)..<end])

            var tableLines: [(lineNumber: Int, text: String)] = []
            for (offset, rawLine) in sectionLines.enumerated() {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { continue }
                if trimmed.hasPrefix("#") { continue }
                if trimmed.hasPrefix("@") { continue }
                guard trimmed.hasPrefix("|") else { continue }
                // 1-based line number within the whole file, for error messages.
                let lineNumber = match.index + 1 + start + 1 + offset + 1
                tableLines.append((lineNumber, trimmed))
            }

            guard let header = tableLines.first else { continue }
            let columns = splitRow(header.text)

            for tableLine in tableLines.dropFirst() {
                let cells = splitRow(tableLine.text)
                guard cells.count == columns.count else {
                    throw ExamplesTableError.raggedRow(
                        outline: outline,
                        lineNumber: tableLine.lineNumber,
                        expectedColumns: columns.count,
                        foundColumns: cells.count,
                        line: tableLine.text
                    )
                }
                var row: ExampleRow = [:]
                for (column, cell) in zip(columns, cells) {
                    row[column] = cell
                }
                rows.append(row)
            }
        }

        return rows
    }

    /// Splits a single `| a | b \| c |` Gherkin table row into trimmed
    /// cells, honouring `\|` as a literal pipe inside a cell.
    private static func splitRow(_ line: String) -> [String] {
        let characters = Array(line)
        var start = 0
        var end = characters.count
        if characters.first == "|" { start = 1 }
        if characters.last == "|" { end = characters.count - 1 }

        var cells: [String] = []
        var current = ""
        var index = start
        while index < end {
            let character = characters[index]
            if character == "\\" && index + 1 < end && characters[index + 1] == "|" {
                current.append("|")
                index += 2
                continue
            }
            if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                index += 1
                continue
            }
            current.append(character)
            index += 1
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }
}
