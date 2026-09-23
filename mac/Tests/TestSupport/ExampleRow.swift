import Foundation

/// Errors thrown by the typed `ExampleRow` accessors below.
public enum ExampleRowError: Error, CustomStringConvertible, Equatable {
    case missingField(String)
    case invalidInt(field: String, value: String)
    case invalidBool(field: String, value: String)
    case invalidIntList(field: String, value: String)

    public var description: String {
        switch self {
        case .missingField(let field):
            return "ExampleRow: missing field '\(field)'"
        case .invalidInt(let field, let value):
            return "ExampleRow: field '\(field)' is not an Int: '\(value)'"
        case .invalidBool(let field, let value):
            return "ExampleRow: field '\(field)' is not a Bool (expected 'true' or 'false'): '\(value)'"
        case .invalidIntList(let field, let value):
            return "ExampleRow: field '\(field)' is not an int list (expected e.g. '1,2' or '[1,2]'): '\(value)'"
        }
    }
}

/// Typed accessors over a Gherkin `Examples:` row, keyed by column header.
public extension Dictionary where Key == String, Value == String {
    /// Returns the raw string value of `field`, throwing if it is absent.
    func string(_ field: String) throws -> String {
        guard let value = self[field] else {
            throw ExampleRowError.missingField(field)
        }
        return value
    }

    /// Parses `field` as an `Int`.
    func int(_ field: String) throws -> Int {
        let value = try string(field)
        guard let parsed = Int(value) else {
            throw ExampleRowError.invalidInt(field: field, value: value)
        }
        return parsed
    }

    /// Parses `field` as a `Bool`, accepting only the literal `true` / `false`.
    func bool(_ field: String) throws -> Bool {
        let value = try string(field)
        switch value {
        case "true": return true
        case "false": return false
        default:
            throw ExampleRowError.invalidBool(field: field, value: value)
        }
    }

    /// Parses `field` as a comma-separated list of `Int`s. Accepts both the
    /// bare form (`0,1,2`) and the bracketed form (`[0,1,2]`, `[]`).
    func intList(_ field: String) throws -> [Int] {
        let raw = try string(field)
        var body = raw.trimmingCharacters(in: .whitespaces)
        if body.hasPrefix("[") && body.hasSuffix("]") {
            body = String(body.dropFirst().dropLast())
        }
        let trimmedBody = body.trimmingCharacters(in: .whitespaces)
        if trimmedBody.isEmpty {
            return []
        }

        var result: [Int] = []
        for part in trimmedBody.split(separator: ",", omittingEmptySubsequences: false) {
            let piece = part.trimmingCharacters(in: .whitespaces)
            guard let number = Int(piece) else {
                throw ExampleRowError.invalidIntList(field: field, value: raw)
            }
            result.append(number)
        }
        return result
    }
}
