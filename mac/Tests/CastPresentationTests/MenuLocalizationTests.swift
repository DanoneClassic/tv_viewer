import CastDomain
import Foundation
import Testing
import TestSupport
@testable import CastPresentation

/// The strings the T6.1 menu needs. Both languages must define each of them
/// (`LocalizationTests` keeps the two tables equal to `L10n.allKeys`).
@Suite struct MenuLocalizationTests {
    @Test(arguments: [
        "menu.addTV", "action.startMirroring", "action.stop", "action.cancel",
        "status.streaming", "status.noAudio", "status.reconnecting",
        "settings.title", "settings.profile", "settings.audio", "settings.display", "settings.display.item",
        "settings.display.main", "settings.launchAtLogin", "settings.launchAtLogin.failed", "settings.appliesNext",
    ])
    func theMenuKeyIsDefined(key: String) {
        #expect(L10n.allKeys.contains(key))
    }

    @Test(arguments: [
        (StreamProfile.lowLatency, "settings.profile.lowLatency"),
        (.balanced, "settings.profile.balanced"),
        (.quality, "settings.profile.quality"),
    ])
    func everyProfileHasItsOwnTitleKey(profile: StreamProfile, key: String) {
        #expect(profile.titleKey == key)
        #expect(L10n.allKeys.contains(key))
    }

    /// The old caption above the address field is replaced by the "Add TV…" button.
    @Test func theAddressCaptionIsGone() {
        #expect(!L10n.allKeys.contains("menu.connectTo"))
    }

    // MARK: Both languages stay in step (T6.3)

    private static func strings(_ language: String) throws -> [String: String] {
        let url = RepoPaths.root.appendingPathComponent("mac/Resources/\(language).lproj/Localizable.strings")
        return try #require(NSDictionary(contentsOf: url) as? [String: String], "\(url.path) is not a strings file")
    }

    private static func plurals(_ language: String) throws -> [String: [String: Any]] {
        let url = RepoPaths.root.appendingPathComponent("mac/Resources/\(language).lproj/Localizable.stringsdict")
        return try #require(NSDictionary(contentsOf: url) as? [String: [String: Any]], "\(url.path) is not a stringsdict")
    }

    /// Every conversion in `text`, such as `@`, `ld` or `1$ld`, in order; `%%` is not one.
    static func specifiers(_ text: String) -> [String] {
        let modifiers = Set("0123456789$.-+# lh")
        var result: [String] = []
        var rest = Substring(text)
        while let percent = rest.firstIndex(of: "%") {
            rest = rest[rest.index(after: percent)...]
            if rest.first == "%" { rest = rest.dropFirst(); continue }
            let spec = rest.prefix { modifiers.contains($0) }
            guard let conversion = rest.dropFirst(spec.count).first else { break }
            result.append(String(spec) + String(conversion))
            rest = rest.dropFirst(spec.count + 1)
        }
        return result
    }

    @Test func swiftIntegersUseTheWidthSafeSpecifier() throws {
        for language in ["en", "ru"] {
            for (key, value) in try Self.strings(language) {
                #expect(!Self.specifiers(value).contains("d"), "\(language) \(key) uses %d, which is 32-bit; use %ld")
            }
        }
    }

    @Test func specifiersMatchInOrderBetweenLanguages() throws {
        let english = try Self.strings("en")
        let russian = try Self.strings("ru")
        for (key, value) in english {
            #expect(Self.specifiers(value) == Self.specifiers(russian[key] ?? ""), "\(key)")
        }
    }

    @Test func specifierParserSkipsLiteralPercent() {
        #expect(Self.specifiers("100%% of %@ and %1$ld") == ["@", "1$ld"])
    }

    @Test(arguments: ["en", "ru"])
    func countsAreStringsdictEntriesNotPlainStrings(language: String) throws {
        let table = try Self.strings(language)
        let plurals = try Self.plurals(language)
        #expect(Set(plurals.keys) == Set(L10n.pluralKeys))
        #expect(Set(table.keys).isDisjoint(with: L10n.pluralKeys))
        #expect(Set(table.keys).union(L10n.pluralKeys) == Set(L10n.allKeys))
    }

    @Test(arguments: [("en", ["one", "other"]), ("ru", ["one", "few", "many", "other"])])
    func everyCountDefinesTheLanguagesPluralForms(language: String, forms: [String]) throws {
        for (key, entry) in try Self.plurals(language) {
            let rule = try #require(entry["count"] as? [String: Any], "\(key) has no count rule")
            #expect(rule["NSStringFormatSpecTypeKey"] as? String == "NSStringPluralRuleType", "\(key)")
            #expect(rule["NSStringFormatValueTypeKey"] as? String == "ld", "\(key)")
            for form in forms {
                let text = try #require(rule[form] as? String, "\(language) \(key) lacks \(form)")
                #expect(Self.specifiers(text) == ["ld"], "\(language) \(key) \(form)")
            }
        }
    }

    /// Views take their text from `L10n`; a quoted literal in a view would escape both tables.
    @Test func viewsHoldNoLiteralUserText() throws {
        let directory = RepoPaths.root.appendingPathComponent("mac/Sources/CastPresentation")
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".swift") }
        let literalCall = ["Text(\"", "Button(\"", "Label(\"", "TextField(\"", "Toggle(\"", "Picker(\"", "Section(\""]
        for file in files {
            let source = try String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8)
            for call in literalCall {
                #expect(!source.contains(call), "\(file) has a literal \(call)")
            }
        }
    }
}
