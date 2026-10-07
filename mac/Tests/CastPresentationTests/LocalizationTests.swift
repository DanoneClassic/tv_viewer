import CastDomain
import Foundation
import Testing
import TestSupport
@testable import CastPresentation

/// The menu's strings live in mac/Resources/<lang>.lproj/Localizable.strings; bundle.sh copies them
/// into the app. These tests keep both languages complete and in step with the keys the code uses.
@Suite struct LocalizationTests {
    private static func strings(_ language: String) throws -> [String: String] {
        let url = RepoPaths.root.appendingPathComponent("mac/Resources/\(language).lproj/Localizable.strings")
        let table = NSDictionary(contentsOf: url) as? [String: String]
        return try #require(table, "\(url.path) is missing or not a strings file")
    }

    @Test(arguments: ["en", "ru"])
    func languageDefinesExactlyTheKeysTheCodeUses(language: String) throws {
        let table = try Self.strings(language)
        #expect(Set(table.keys) == Set(L10n.allKeys))
    }

    @Test(arguments: ["en", "ru"])
    func noTranslationIsBlank(language: String) throws {
        let table = try Self.strings(language)
        #expect(table.values.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }

    @Test func formatPlaceholdersMatchBetweenLanguages() throws {
        let english = try Self.strings("en")
        let russian = try Self.strings("ru")
        for (key, value) in english {
            #expect(Self.placeholders(value) == Self.placeholders(russian[key] ?? ""), "\(key)")
        }
    }

    @Test(arguments: [(ManualEntryError.empty, "manual.error.empty"), (.badPort, "manual.error.badPort")])
    func manualEntryErrorsHaveTheirOwnKeys(error: ManualEntryError, key: String) {
        #expect(error.messageKey == key)
    }

    @Test func failureKeysAreAllListed() {
        let failures: [SessionFailure] = [.connection, .timeout, .versionMismatch, .pairingFailed, .protocolError, .busy, .mirroring]
        #expect(Set(failures.map(\.messageKey)).isSubset(of: Set(L10n.allKeys)))
    }

    private static func placeholders(_ text: String) -> [String] {
        text.split(separator: "%").dropFirst().compactMap { $0.first.map(String.init) }
    }
}
