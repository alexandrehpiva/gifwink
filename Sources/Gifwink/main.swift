import AppKit
import GifwinkCore

// Command line modes run without a user interface; anything else starts the menu bar app.
let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.contains("--version") {
    print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
    exit(0)
}

if arguments.contains("--check") {
    let granted = ScreenCapturePermission.isGranted
    print("screen-recording: \(granted ? "granted" : "denied")")
    print("bundle-identifier: \(Bundle.main.bundleIdentifier ?? "none")")
    print("capture-shortcut: \(AppSettings().captureShortcut.displayString)")
    exit(granted ? 0 : 1)
}

if let index = arguments.firstIndex(of: "--capture-test") {
    exit(CaptureTest.run(arguments: Array(arguments[(index + 1)...])))
}

if let index = arguments.firstIndex(of: "--capture-rate") {
    exit(CaptureRate.run(arguments: Array(arguments[(index + 1)...])))
}

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let delegate = MainActor.assumeIsolated { AppDelegate() }
application.delegate = delegate
application.run()
