import Foundation
import Testing

@testable import GifwinkCore

@Suite("Localization")
struct LocalizationTests {
    private func keys(of code: String) -> Set<String> { Set(LocaleCatalog.table(for: code).keys) }

    @Test("Given every supported language, when its file is read, then it has exactly the keys of L10nKey")
    func everyLanguageHasEveryKey() {
        let expected = Set(L10nKey.allCases.map(\.rawValue))
        for code in LocaleCatalog.supportedCodes {
            let present = keys(of: code)
            #expect(expected.subtracting(present).isEmpty, "\(code) misses \(expected.subtracting(present))")
            #expect(
                present.subtracting(expected).isEmpty, "\(code) has extra \(present.subtracting(expected))")
        }
    }

    @Test("Given two languages, when a key has placeholders, then both use the same placeholders")
    func placeholdersMatch() throws {
        let english = LocaleCatalog.table(for: "en-US")
        let portuguese = LocaleCatalog.table(for: "pt-BR")
        let pattern = try Regex("%(?:\\d+\\$)?[@dsf%]")
        for (key, text) in english {
            let a = text.matches(of: pattern).map { String($0.output[0].substring ?? "") }.sorted()
            let b = (portuguese[key] ?? "").matches(of: pattern).map { String($0.output[0].substring ?? "") }
                .sorted()
            #expect(a == b, "placeholders differ for \(key)")
        }
    }

    @Test("Given no empty values, when files are read, then every string has text")
    func noEmptyValues() {
        for code in LocaleCatalog.supportedCodes {
            for (key, value) in LocaleCatalog.table(for: code) {
                #expect(!value.trimmingCharacters(in: .whitespaces).isEmpty, "\(code).\(key) is empty")
            }
        }
    }

    @Test("Given the system prefers Brazilian Portuguese, when following the system, then pt-BR is used")
    func followsSystemPortuguese() {
        let localizer = Localizer(choice: .system, preferredLanguages: ["pt-BR", "en-US"])
        #expect(localizer.resolvedCode == "pt-BR")
        #expect(localizer.string(.hudRecord) == "Gravar")
    }

    @Test("Given the system prefers an unsupported language, when following the system, then English is used")
    func fallsBackToEnglish() {
        let localizer = Localizer(choice: .system, preferredLanguages: ["ja-JP", "fr-FR"])
        #expect(localizer.resolvedCode == "en-US")
        #expect(localizer.string(.hudRecord) == "Record")
    }

    @Test("Given a manual choice, when the system language differs, then the choice wins")
    func manualChoiceWins() {
        let localizer = Localizer(choice: .english, preferredLanguages: ["pt-BR"])
        #expect(localizer.string(.hudCancel) == "Cancel")
    }

    @Test("Given a format string, when arguments are passed, then they are substituted")
    func formatsArguments() {
        let localizer = Localizer(choice: .english)
        #expect(localizer.string(.hudDimensions, 640, 480) == "640 x 480 px")
    }
}
