import AppKit
import GifwinkCore
import SwiftUI

@MainActor
final class SettingsWindowController {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable]
        window.title = model.text(.settingsTitle)
        window.setContentSize(NSSize(width: 540, height: 640))
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.window = nil }
        }
    }

    func refreshTitle() {
        window?.title = model.text(.settingsTitle)
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            recordingSection
            qualitySection
            outputSection
            shortcutsSection
            languageSection
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, minHeight: 600)
        .onChange(of: model.settings.language) { _, _ in
            NSApp.windows.first { $0.contentViewController is NSHostingController<SettingsView> }?.title =
                model.text(.settingsTitle)
        }
    }

    // MARK: Sections

    private var recordingSection: some View {
        Section(model.text(.settingsSectionRecording)) {
            LabeledContent(model.text(.settingsFramesPerSecond)) {
                HStack {
                    Slider(
                        value: Binding(
                            get: { Double(model.settings.framesPerSecond) },
                            set: { value in model.update { $0.framesPerSecond = Int(value.rounded()) } }),
                        in: Double(AppSettings.fpsRange.lowerBound)...Double(AppSettings.fpsRange.upperBound),
                        step: 1
                    )
                    .frame(width: 180)
                    .accessibilityLabel(model.text(.settingsFramesPerSecond))
                    Text(model.text(.hudFramesPerSecond, model.settings.framesPerSecond))
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                }
            }
            Toggle(
                model.text(.settingsShowCursor),
                isOn: Binding(
                    get: { model.settings.showsCursor },
                    set: { value in model.update { $0.showsCursor = value } }))
        }
    }

    private var qualitySection: some View {
        Section(model.text(.settingsSectionQuality)) {
            Picker(
                model.text(.settingsPreset),
                selection: Binding(
                    get: { model.settings.preset }, set: { value in model.update { $0.preset = value } })
            ) {
                ForEach(QualityPreset.allCases, id: \.self) { preset in
                    Text(presetName(preset)).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .disabled(model.settings.useAdvanced)
            Text(presetDetail(model.settings.preset))
                .font(.callout)
                .foregroundStyle(Color.textSecondary)

            Toggle(
                model.text(.settingsAdvanced),
                isOn: Binding(
                    get: { model.settings.useAdvanced },
                    set: { value in
                        model.update {
                            if value { $0.advanced = $0.preset.options }
                            $0.useAdvanced = value
                        }
                    }))

            if model.settings.useAdvanced {
                LabeledContent(model.text(.settingsColors)) {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { Double(model.settings.advanced.colorCount) },
                                set: { value in model.update { $0.advanced.colorCount = Int(value.rounded()) }
                                }),
                            in: Double(
                                EncodingOptions.colorRange.lowerBound)...Double(
                                    EncodingOptions.colorRange.upperBound),
                            step: 8
                        )
                        .frame(width: 180)
                        .accessibilityLabel(model.text(.settingsColors))
                        Text(verbatim: "\(model.settings.advanced.colorCount)")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                Picker(
                    model.text(.settingsDither),
                    selection: Binding(
                        get: { model.settings.advanced.dither },
                        set: { value in model.update { $0.advanced.dither = value } })
                ) {
                    ForEach(DitherLevel.allCases, id: \.self) { level in
                        Text(ditherName(level)).tag(level)
                    }
                }
                .pickerStyle(.segmented)
                Picker(
                    model.text(.settingsScale),
                    selection: Binding(
                        get: { model.settings.advanced.scalePercent },
                        set: { value in model.update { $0.advanced.scalePercent = value } })
                ) {
                    ForEach(EncodingOptions.scaleChoices, id: \.self) { percent in
                        Text(model.text(.settingsScaleValue, percent)).tag(percent)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private var outputSection: some View {
        Section(model.text(.settingsSectionOutput)) {
            LabeledContent(model.text(.settingsFolder)) {
                VStack(alignment: .trailing, spacing: Theme.Spacing.s) {
                    Text(verbatim: model.settings.saveFolderURL.path(percentEncoded: false))
                        .font(.callout)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 260, alignment: .trailing)
                    HStack {
                        Button(model.text(.settingsChooseFolder), action: chooseFolder)
                        Button(model.text(.settingsResetFolder)) { model.update { $0.saveFolderPath = nil } }
                            .disabled(model.settings.saveFolderPath == nil)
                    }
                }
            }
        }
    }

    private var shortcutsSection: some View {
        Section(model.text(.settingsSectionShortcuts)) {
            shortcutRow(role: .capture, title: .settingsCaptureShortcut, defaultValue: .defaultCapture)
            shortcutRow(role: .pauseResume, title: .settingsPauseShortcut, defaultValue: .defaultPauseResume)
            Text(model.text(.shortcutHint))
                .font(.callout)
                .foregroundStyle(Color.textSecondary)
        }
    }

    private func shortcutRow(role: ShortcutRole, title: L10nKey, defaultValue: GlobalShortcut) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            LabeledContent(model.text(title)) {
                HStack {
                    ShortcutRecorder(
                        shortcut: model.binding(for: role), promptText: model.text(.shortcutPrompt),
                        listeningText: model.text(.shortcutListening), accessibilityText: model.text(title)
                    ) { captured in
                        model.setShortcut(captured, for: role)
                    }
                    .frame(width: 190, height: Theme.minimumTarget)
                    Button(model.text(.shortcutReset)) { model.setShortcut(defaultValue, for: role) }
                        .disabled(model.binding(for: role) == defaultValue)
                }
            }
            if let message = model.shortcutMessages[role] {
                Label {
                    Text(verbatim: message)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.callout)
                .foregroundStyle(Color.recording)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var languageSection: some View {
        Section(model.text(.settingsSectionLanguage)) {
            Picker(
                model.text(.settingsSectionLanguage),
                selection: Binding(
                    get: { model.settings.language }, set: { value in model.update { $0.language = value } })
            ) {
                ForEach(LanguageChoice.allCases, id: \.self) { choice in
                    Text(languageName(choice)).tag(choice)
                }
            }
            Text(model.text(.settingsLanguageNote))
                .font(.callout)
                .foregroundStyle(Color.textSecondary)
        }
    }

    // MARK: Names

    private func presetName(_ preset: QualityPreset) -> String {
        switch preset {
        case .small: model.text(.presetSmall)
        case .balanced: model.text(.presetBalanced)
        case .best: model.text(.presetBest)
        }
    }

    private func presetDetail(_ preset: QualityPreset) -> String {
        switch preset {
        case .small: model.text(.presetSmallDetail)
        case .balanced: model.text(.presetBalancedDetail)
        case .best: model.text(.presetBestDetail)
        }
    }

    private func ditherName(_ level: DitherLevel) -> String {
        switch level {
        case .off: model.text(.ditherOff)
        case .light: model.text(.ditherLight)
        case .strong: model.text(.ditherStrong)
        }
    }

    private func languageName(_ choice: LanguageChoice) -> String {
        switch choice {
        case .system: model.text(.languageSystem)
        case .english: model.text(.languageEnglish)
        case .portugueseBrazil: model.text(.languagePortuguese)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = model.text(.settingsChooseFolderPrompt)
        panel.directoryURL = model.settings.saveFolderURL
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.update { $0.saveFolderPath = url.path(percentEncoded: false) }
    }
}
