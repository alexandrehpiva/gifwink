import AppKit
import GifwinkCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let welcomeSeenKey = "welcome.seen"

    private let model = AppModel()
    private var statusItem: NSStatusItem?
    private var flow: RecordingFlowController!
    private var settingsWindow: SettingsWindowController!
    private var welcomeWindow: WelcomeWindowController!
    private var previewWindow: PreviewWindowController!
    private var popup: ResultPopupController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        settingsWindow = SettingsWindowController(model: model)
        welcomeWindow = WelcomeWindowController(model: model)
        previewWindow = PreviewWindowController(model: model)
        popup = ResultPopupController(
            model: model, onOpenPreview: { [weak self] in self?.previewWindow.show($0) },
            onOpenPermissionSettings: {
                if let url = ScreenCapturePermission.settingsURL { NSWorkspace.shared.open(url) }
            })
        flow = RecordingFlowController(
            model: model, popup: popup, showWelcome: { [weak self] in self?.welcomeWindow.show() })
        flow.onPhaseChange = { [weak self] phase in self?.updateStatusIcon(for: phase) }

        model.onCaptureShortcut = { [weak self] in self?.flow.captureShortcutPressed() }
        model.onPauseShortcut = { [weak self] in self?.flow.pauseShortcutPressed() }
        model.registerShortcuts()

        installStatusItem()
        if !UserDefaults.standard.bool(forKey: Self.welcomeSeenKey) || !model.permissionGranted {
            UserDefaults.standard.set(true, forKey: Self.welcomeSeenKey)
            welcomeWindow.show()
        }
    }

    // MARK: Status item

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.glyph(recording: false)
        item.button?.setAccessibilityLabel(model.text(.statusItemLabel))
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        menuNeedsUpdate(menu)
    }

    private func updateStatusIcon(for phase: RecordingFlowController.Phase) {
        let active = phase == .recording || phase == .paused || phase == .encoding
        statusItem?.button?.image = Self.glyph(recording: active)
    }

    private static func glyph(recording: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            BrandArt.drawMenuBarGlyph(
                in: context, size: rect.width, state: recording ? .recording : .template)
            return true
        }
        image.isTemplate = !recording
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let phase = flow.phase
        switch phase {
        case .idle, .selecting:
            let record = NSMenuItem(
                title: model.text(.menuRecord), action: #selector(record), keyEquivalent: "")
            apply(model.settings.captureShortcut, to: record)
            menu.addItem(record)
        case .recording, .paused, .encoding:
            let stop = NSMenuItem(
                title: model.text(.menuStop), action: #selector(stopRecording), keyEquivalent: "")
            apply(model.settings.captureShortcut, to: stop)
            stop.isEnabled = phase != .encoding
            menu.addItem(stop)
            let pauseTitle = phase == .paused ? model.text(.menuResume) : model.text(.menuPause)
            let pause = NSMenuItem(title: pauseTitle, action: #selector(togglePause), keyEquivalent: "")
            apply(model.settings.pauseShortcut, to: pause)
            pause.isEnabled = phase != .encoding
            menu.addItem(pause)
        }
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(title: model.text(.menuOpenFolder), action: #selector(openFolder), keyEquivalent: ""))
        menu.addItem(
            NSMenuItem(title: model.text(.menuSettings), action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(
            NSMenuItem(title: model.text(.menuWelcome), action: #selector(openWelcome), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: model.text(.menuQuit), action: #selector(quit), keyEquivalent: "q"))
        for item in menu.items { item.target = self }
    }

    private func apply(_ shortcut: GlobalShortcut, to item: NSMenuItem) {
        guard let label = KeyCode.label(for: shortcut.keyCode), label.count == 1 else { return }
        item.keyEquivalent = label.lowercased()
        var mask: NSEvent.ModifierFlags = []
        if shortcut.modifiers.contains(.control) { mask.insert(.control) }
        if shortcut.modifiers.contains(.option) { mask.insert(.option) }
        if shortcut.modifiers.contains(.shift) { mask.insert(.shift) }
        if shortcut.modifiers.contains(.command) { mask.insert(.command) }
        item.keyEquivalentModifierMask = mask
    }

    // MARK: Actions

    @objc private func record() { flow.beginSelection() }
    @objc private func stopRecording() { flow.stop() }
    @objc private func togglePause() { flow.togglePause() }
    @objc private func openSettings() { settingsWindow.show() }

    /// Opening the app again (Launchpad, Spotlight, Finder) while it runs opens Settings, so the
    /// app stays reachable when macOS hides the menu bar icon because the bar is full.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return true
    }
    @objc private func openWelcome() { welcomeWindow.show() }
    @objc private func quit() { NSApp.terminate(nil) }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        switch flow.phase {
        case .recording, .paused, .encoding:
            let alert = NSAlert()
            alert.messageText = model.text(.quitWhileRecordingTitle)
            alert.informativeText = model.text(.quitWhileRecordingMessage)
            alert.addButton(withTitle: model.text(.cancel))
            alert.addButton(withTitle: model.text(.quitWhileRecordingConfirm))
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        default:
            return .terminateNow
        }
    }

    @objc private func openFolder() {
        let folder = model.settings.saveFolderURL
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}
