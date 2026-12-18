import Foundation

public enum LanguageChoice: String, Codable, CaseIterable, Sendable {
    case system
    case english = "en"
    case portugueseBrazil = "pt-BR"
}

/// Everything the user can change in Settings.
public struct AppSettings: Codable, Equatable, Sendable {
    public static let fpsRange = 5...30

    public var framesPerSecond: Int
    public var preset: QualityPreset
    /// When `true`, `advanced` replaces the preset's options.
    public var useAdvanced: Bool
    public var advanced: EncodingOptions
    /// Folder for saved GIFs. `nil` means `~/Pictures/Gifwink`.
    public var saveFolderPath: String?
    public var captureShortcut: GlobalShortcut
    public var pauseShortcut: GlobalShortcut
    public var language: LanguageChoice
    public var showsCursor: Bool

    public init(
        framesPerSecond: Int = 15,
        preset: QualityPreset = .balanced,
        useAdvanced: Bool = false,
        advanced: EncodingOptions = QualityPreset.balanced.options,
        saveFolderPath: String? = nil,
        captureShortcut: GlobalShortcut = .defaultCapture,
        pauseShortcut: GlobalShortcut = .defaultPauseResume,
        language: LanguageChoice = .system,
        showsCursor: Bool = true
    ) {
        self.framesPerSecond = min(max(framesPerSecond, Self.fpsRange.lowerBound), Self.fpsRange.upperBound)
        self.preset = preset
        self.useAdvanced = useAdvanced
        self.advanced = advanced
        self.saveFolderPath = saveFolderPath
        self.captureShortcut = captureShortcut
        self.pauseShortcut = pauseShortcut
        self.language = language
        self.showsCursor = showsCursor
    }

    /// The options the encoder actually uses.
    public var effectiveOptions: EncodingOptions {
        useAdvanced ? advanced : preset.options
    }

    public var saveFolderURL: URL {
        if let saveFolderPath, !saveFolderPath.isEmpty {
            return URL(fileURLWithPath: saveFolderPath, isDirectory: true)
        }
        return Self.defaultSaveFolder
    }

    public static var defaultSaveFolder: URL {
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Gifwink", isDirectory: true)
    }
}
