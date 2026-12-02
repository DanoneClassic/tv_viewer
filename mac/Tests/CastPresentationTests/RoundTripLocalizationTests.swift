import Foundation
import Testing
import TestSupport
@testable import CastPresentation

/// The quiet "round trip" caption of the menu (docs/protocol.md §4.10).
@Suite struct RoundTripLocalizationTests {
    @Test func theCaptionKeyIsRegistered() {
        #expect(L10n.allKeys.contains("status.roundTrip"))
        #expect(!L10n.pluralKeys.contains("status.roundTrip"))
    }

    @Test(arguments: [
        ("en", "Round trip ~%ld ms"),
        ("ru", "Отклик ~%ld мс"),
    ])
    func theCaptionReadsNaturallyInEachLanguage(language: String, expected: String) throws {
        let url = RepoPaths.root.appendingPathComponent("mac/Resources/\(language).lproj/Localizable.strings")
        let table = try #require(NSDictionary(contentsOf: url) as? [String: String])

        #expect(table["status.roundTrip"] == expected)
    }
}
