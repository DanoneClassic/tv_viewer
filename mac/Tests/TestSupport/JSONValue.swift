import Foundation

/// A minimal JSON value tree, used to hold the free-form `input` and
/// `expected` payloads of a `GoldenCase` without committing to a fixed
/// Swift type per wire format.
public enum JSONValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
}

extension JSONValue: Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value"
            )
        }
    }
}

/// Errors thrown by the typed `JSONValue` accessors.
public enum JSONValueError: Error, CustomStringConvertible, Equatable {
    case missingKey(String)
    case typeMismatch(key: String, expected: String, value: JSONValue)
    case invalidHex(key: String, value: String)

    public var description: String {
        switch self {
        case .missingKey(let key):
            return "JSONValue: missing key '\(key)'"
        case .typeMismatch(let key, let expected, let value):
            return "JSONValue: field '\(key)' is not \(expected): \(value)"
        case .invalidHex(let key, let value):
            return "JSONValue: field '\(key)' is not lowercase hex: '\(value)'"
        }
    }
}

public extension JSONValue {
    /// Navigates into an object field. `nil` if `self` is not an object or
    /// the key is absent.
    subscript(key: String) -> JSONValue? {
        if case .object(let fields) = self { return fields[key] }
        return nil
    }

    /// Navigates into an array element. `nil` if `self` is not an array or
    /// the index is out of bounds.
    subscript(index: Int) -> JSONValue? {
        if case .array(let elements) = self, elements.indices.contains(index) { return elements[index] }
        return nil
    }

    /// Converts `self` to a `[String: JSONValue]`, throwing otherwise.
    func object() throws -> [String: JSONValue] {
        guard case .object(let fields) = self else {
            throw JSONValueError.typeMismatch(key: "<value>", expected: "an object", value: self)
        }
        return fields
    }

    /// Converts `self` to a `[JSONValue]`, throwing otherwise.
    func array() throws -> [JSONValue] {
        guard case .array(let elements) = self else {
            throw JSONValueError.typeMismatch(key: "<value>", expected: "an array", value: self)
        }
        return elements
    }

    /// Converts `self` to a `String`, throwing otherwise.
    func string() throws -> String {
        guard case .string(let value) = self else {
            throw JSONValueError.typeMismatch(key: "<value>", expected: "a string", value: self)
        }
        return value
    }

    /// Converts `self` to a whole-number `Int`, throwing otherwise.
    func int() throws -> Int {
        guard case .number(let value) = self, value.truncatingRemainder(dividingBy: 1) == 0 else {
            throw JSONValueError.typeMismatch(key: "<value>", expected: "an Int", value: self)
        }
        return Int(value)
    }

    /// Converts `self` to a `Bool`, throwing otherwise.
    func bool() throws -> Bool {
        guard case .bool(let value) = self else {
            throw JSONValueError.typeMismatch(key: "<value>", expected: "a Bool", value: self)
        }
        return value
    }

    /// Decodes `self` as a lowercase hex string into raw bytes.
    func hexBytes() throws -> [UInt8] {
        let hex = try string()
        return try JSONValue.decodeHex(hex, key: "<value>")
    }

    /// Decodes `self` as a lowercase hex string into `Data`.
    func hexData() throws -> Data {
        Data(try hexBytes())
    }

    // MARK: Keyed convenience accessors (object field + conversion in one call)

    func object(_ key: String) throws -> [String: JSONValue] {
        let value = try field(key)
        guard case .object(let fields) = value else {
            throw JSONValueError.typeMismatch(key: key, expected: "an object", value: value)
        }
        return fields
    }

    func array(_ key: String) throws -> [JSONValue] {
        let value = try field(key)
        guard case .array(let elements) = value else {
            throw JSONValueError.typeMismatch(key: key, expected: "an array", value: value)
        }
        return elements
    }

    func string(_ key: String) throws -> String {
        let value = try field(key)
        guard case .string(let string) = value else {
            throw JSONValueError.typeMismatch(key: key, expected: "a string", value: value)
        }
        return string
    }

    func int(_ key: String) throws -> Int {
        let value = try field(key)
        guard case .number(let number) = value, number.truncatingRemainder(dividingBy: 1) == 0 else {
            throw JSONValueError.typeMismatch(key: key, expected: "an Int", value: value)
        }
        return Int(number)
    }

    func bool(_ key: String) throws -> Bool {
        let value = try field(key)
        guard case .bool(let bool) = value else {
            throw JSONValueError.typeMismatch(key: key, expected: "a Bool", value: value)
        }
        return bool
    }

    func hexBytes(_ key: String) throws -> [UInt8] {
        let value = try field(key)
        let hex = try value.string()
        return try JSONValue.decodeHex(hex, key: key)
    }

    func hexData(_ key: String) throws -> Data {
        Data(try hexBytes(key))
    }

    private func field(_ key: String) throws -> JSONValue {
        guard let value = self[key] else {
            throw JSONValueError.missingKey(key)
        }
        return value
    }

    private static func decodeHex(_ hex: String, key: String) throws -> [UInt8] {
        guard hex.count % 2 == 0 else {
            throw JSONValueError.invalidHex(key: key, value: hex)
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else {
                throw JSONValueError.invalidHex(key: key, value: hex)
            }
            bytes.append(byte)
            index = next
        }
        return bytes
    }
}
