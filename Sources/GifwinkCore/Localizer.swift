import Foundation

/// Looks up UI strings from the JSON locale files, with English as the fallback.
///
/// Adding a language means adding one `<code>.json` file with every key of `L10nKey` and listing the code
/// in `LocaleCatalog.supportedCodes`. A test fails when any language misses a key.
public struct Localizer: Sendable {
    public let resolvedCode: String
    private let table: [String: String]
    private let fallbackTable: [String: String]

    /// - Parameters:
    ///   - choice: the user's setting. `.system` follows `preferredLanguages`.
    ///   - preferredLanguages: the system's language list, most preferred first.
    public init(choice: LanguageChoice, preferredLanguages: [String] = Locale.preferredLanguages) {
        let code = LocaleCatalog.resolve(choice: choice, preferredLanguages: preferredLanguages)
        resolvedCode = code
        fallbackTable = LocaleCatalog.table(for: LocaleCatalog.fallbackCode)
        table = code == LocaleCatalog.fallbackCode ? fallbackTable : LocaleCatalog.table(for: code)
    }

    public func string(_ key: L10nKey) -> String {
        table[key.rawValue] ?? fallbackTable[key.rawValue] ?? key.rawValue
    }

    public func string(_ key: L10nKey, _ arguments: CVarArg...) -> String {
        String(format: string(key), locale: Locale(identifier: resolvedCode), arguments: arguments)
    }
}

public enum LocaleCatalog {
    public static let fallbackCode = "en-US"
    public static let supportedCodes = ["en-US", "pt-BR"]

    /// Maps the user's choice and the system language list to one supported code.
    public static func resolve(choice: LanguageChoice, preferredLanguages: [String]) -> String {
        switch choice {
        case .english: return "en-US"
        case .portugueseBrazil: return "pt-BR"
        case .system:
            for language in preferredLanguages {
                let lowered = language.lowercased()
                if lowered.hasPrefix("pt") { return "pt-BR" }
                if lowered.hasPrefix("en") { return "en-US" }
            }
            return fallbackCode
        }
    }

    public static func table(for code: String) -> [String: String] {
        guard let url = fileURL(for: code), let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return decoded
    }

    /// Packaged app: `Contents/Resources/Locales`. Development and tests: the SwiftPM resource bundle (debug), or the one next to a release executable.
    static func fileURL(for code: String) -> URL? {
        if let packaged = Bundle.main.resourceURL?.appendingPathComponent("Locales/\(code).json"),
            FileManager.default.fileExists(atPath: packaged.path)
        {
            return packaged
        }
        #if DEBUG
            // The SwiftPM accessor embeds the absolute build path, so release binaries avoid it.
            return Bundle.module.url(forResource: code, withExtension: "json", subdirectory: "Locales")
        #else
            let beside = Bundle.main.bundleURL.appendingPathComponent(
                "Gifwink_GifwinkCore.bundle/Locales/\(code).json")
            return FileManager.default.fileExists(atPath: beside.path) ? beside : nil
        #endif
    }
}
