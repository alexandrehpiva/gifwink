import Foundation

/// Persists `AppSettings` as JSON in `UserDefaults`. Pass an ephemeral suite in tests.
public struct UserDefaultsSettingsStore: SettingsStoring {
    public static let storageKey = "settings.v1"

    private nonisolated(unsafe) let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> AppSettings {
        guard let data = defaults.data(forKey: Self.storageKey),
            let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else { return AppSettings() }
        return AppSettings(
            framesPerSecond: settings.framesPerSecond, preset: settings.preset,
            useAdvanced: settings.useAdvanced, advanced: settings.advanced,
            saveFolderPath: settings.saveFolderPath, captureShortcut: settings.captureShortcut,
            pauseShortcut: settings.pauseShortcut, language: settings.language,
            showsCursor: settings.showsCursor)
    }

    public func save(_ settings: AppSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
