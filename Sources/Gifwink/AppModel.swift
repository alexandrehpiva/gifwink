import AppKit
import Combine
import GifwinkCore

/// The single source of truth for settings, language and shortcut registration.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var settings: AppSettings
    @Published private(set) var localizer: Localizer
    @Published private(set) var permissionGranted: Bool
    @Published private(set) var shortcutMessages: [ShortcutRole: String] = [:]

    private let store: any SettingsStoring
    private let registry: any ShortcutRegistering
    private let validator: ShortcutValidator
    var onCaptureShortcut: (() -> Void)?
    var onPauseShortcut: (() -> Void)?

    init(
        store: any SettingsStoring = UserDefaultsSettingsStore(),
        registry: any ShortcutRegistering = CarbonShortcutRegistry()
    ) {
        self.store = store
        self.registry = registry
        validator = ShortcutValidator(systemShortcuts: SystemShortcutReader.currentSystemShortcuts())
        let loaded = store.load()
        settings = loaded
        localizer = Localizer(choice: loaded.language)
        permissionGranted = ScreenCapturePermission.isGranted
    }

    // MARK: Strings

    func text(_ key: L10nKey) -> String { localizer.string(key) }

    func text(_ key: L10nKey, _ arguments: CVarArg...) -> String {
        String(
            format: localizer.string(key), locale: Locale(identifier: localizer.resolvedCode),
            arguments: arguments)
    }

    func message(for failure: RecordingFailure) -> String {
        switch failure {
        case .permissionDenied: text(.errorPermission)
        case .noDisplay: text(.errorNoDisplay)
        case .diskFull: text(.errorDiskFull)
        case .saveFailed(let detail): text(.errorSaveFailed, detail)
        case .captureFailed(let detail): text(.errorCaptureFailed, detail)
        case .nothingRecorded: text(.errorNothingRecorded)
        }
    }

    // MARK: Settings

    func update(_ change: (inout AppSettings) -> Void) {
        var next = settings
        change(&next)
        guard next != settings else { return }
        let languageChanged = next.language != settings.language
        settings = next
        store.save(next)
        if languageChanged {
            localizer = Localizer(choice: next.language)
        }
    }

    func refreshPermission() {
        permissionGranted = ScreenCapturePermission.isGranted
    }

    // MARK: Shortcuts

    func registerShortcuts() {
        for role in ShortcutRole.allCases {
            do {
                try registry.register(binding(for: role), role: role) { [weak self] in
                    Task { @MainActor in self?.fire(role) }
                }
                shortcutMessages[role] = nil
            } catch ShortcutError.alreadyInUse {
                shortcutMessages[role] = text(.errorShortcutInUse)
            } catch ShortcutError.registrationFailed(let code) {
                shortcutMessages[role] = text(.errorShortcutFailed, Int(code))
            } catch {
                shortcutMessages[role] = String(describing: error)
            }
        }
    }

    func binding(for role: ShortcutRole) -> GlobalShortcut {
        switch role {
        case .capture: settings.captureShortcut
        case .pauseResume: settings.pauseShortcut
        }
    }

    /// Validates and registers a new combination. Returns `true` when it was accepted.
    @discardableResult
    func setShortcut(_ shortcut: GlobalShortcut, for role: ShortcutRole) -> Bool {
        let other = binding(for: role == .capture ? .pauseResume : .capture)
        if let rejection = validator.validate(shortcut, other: other) {
            shortcutMessages[role] =
                switch rejection {
                case .missingModifier: text(.shortcutMissingModifier)
                case .reservedBySystem: text(.shortcutReserved)
                case .duplicate: text(.shortcutDuplicate)
                }
            return false
        }
        do {
            try registry.register(shortcut, role: role) { [weak self] in
                Task { @MainActor in self?.fire(role) }
            }
        } catch ShortcutError.alreadyInUse {
            shortcutMessages[role] = text(.errorShortcutInUse)
            return false
        } catch ShortcutError.registrationFailed(let code) {
            shortcutMessages[role] = text(.errorShortcutFailed, Int(code))
            return false
        } catch {
            shortcutMessages[role] = String(describing: error)
            return false
        }
        shortcutMessages[role] = nil
        update {
            switch role {
            case .capture: $0.captureShortcut = shortcut
            case .pauseResume: $0.pauseShortcut = shortcut
            }
        }
        return true
    }

    private func fire(_ role: ShortcutRole) {
        switch role {
        case .capture: onCaptureShortcut?()
        case .pauseResume: onPauseShortcut?()
        }
    }
}
