import AppKit
import GifwinkCore
import SwiftUI

@MainActor
final class WelcomeWindowController {
    private let model: AppModel
    private var window: NSWindow?
    private var poll: Timer?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingController(
            rootView: WelcomeView(model: model) { [weak self] in self?.window?.close() })
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable]
        window.title = model.text(.welcomeTitle)
        window.setContentSize(NSSize(width: 480, height: 440))
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.refreshPermission() }
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.poll?.invalidate()
                self?.window = nil
            }
        }
    }
}

struct WelcomeView: View {
    @ObservedObject var model: AppModel
    let done: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text(model.text(.welcomeTitle))
                .font(.system(.title, design: .rounded).weight(.semibold))
            Text(model.text(.welcomeBody))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: Theme.Spacing.s) {
                Image(
                    systemName: model.permissionGranted
                        ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
                )
                .foregroundStyle(model.permissionGranted ? Color.brandAccent : Color.pausedTint)
                Text(
                    model.permissionGranted
                        ? model.text(.welcomePermissionGranted) : model.text(.welcomePermissionMissing))
            }
            .font(.callout.weight(.medium))
            .accessibilityElement(children: .combine)

            if !model.permissionGranted {
                HStack {
                    Button(model.text(.welcomeGrant)) { ScreenCapturePermission.request() }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.brandAccent)
                        .controlSize(.large)
                    Button(model.text(.welcomeOpenSettings)) {
                        if let url = ScreenCapturePermission.settingsURL { NSWorkspace.shared.open(url) }
                    }
                    .controlSize(.large)
                }
                Text(model.text(.welcomeRestartHint))
                    .font(.callout)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                Button(model.text(.welcomeRelaunch), action: Relauncher.relaunch)
                    .controlSize(.large)
            } else {
                Text(model.text(.welcomeShortcut, model.settings.captureShortcut.displayString))
                    .font(.system(.body, design: .rounded))
                Text(model.text(.welcomeMonthlyNote))
                    .font(.callout)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }

            Button(model.text(.welcomeDone), action: done)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 480)
    }
}

enum Relauncher {
    /// Starts a fresh copy of the app and quits this one, so a new permission takes effect.
    @MainActor static func relaunch() {
        // A helper outlives this process: it waits for the shortcuts to be released, then opens a new copy.
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "sleep 1; /usr/bin/open -n \"$1\"", "relaunch", Bundle.main.bundleURL.path]
        try? helper.run()
        NSApp.terminate(nil)
    }
}
