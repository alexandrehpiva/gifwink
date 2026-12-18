// A small animated window used as a neutral recording target for the README GIF and manual tests.
// It shows no personal data. Run: swift scripts/demo-window.swift
import AppKit

final class DemoView: NSView {
    private var tick = 0
    private let lines = [
        "Record any area of the screen.",
        "Pause, resume, stop.",
        "The GIF lands on your clipboard.",
        "Paste it into a chat or an issue.",
    ]

    override var isFlipped: Bool { true }

    func advance() {
        tick += 1
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 1).setFill()
        bounds.fill()

        let phase = Double(tick) / 20
        let ballX = 60 + (bounds.width - 120) * (0.5 + 0.5 * sin(phase))
        let ballY = 120 + 36 * abs(sin(phase * 2.2))
        NSColor(srgbRed: 0.88, green: 0.11, blue: 0.28, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: ballX - 22, y: ballY - 22, width: 44, height: 44)).fill()

        let barRect = NSRect(x: 60, y: 220, width: bounds.width - 120, height: 14)
        NSColor(white: 0.82, alpha: 1).setFill()
        NSBezierPath(roundedRect: barRect, xRadius: 7, yRadius: 7).fill()
        var filled = barRect
        filled.size.width *= CGFloat((tick % 80)) / 80
        NSColor(srgbRed: 0.15, green: 0.39, blue: 0.92, alpha: 1).setFill()
        NSBezierPath(roundedRect: filled, xRadius: 7, yRadius: 7).fill()

        let line = lines[(tick / 40) % lines.count]
        let shown = String(line.prefix(min(line.count, (tick % 40) * 2)))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 24, weight: .semibold), .foregroundColor: NSColor(white: 0.1, alpha: 1),
        ]
        (shown as NSString).draw(at: NSPoint(x: 60, y: 270), withAttributes: attributes)

        let title: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor(white: 0.35, alpha: 1),
        ]
        ("Demo window" as NSString).draw(at: NSPoint(x: 60, y: 40), withAttributes: title)
    }
}

let application = NSApplication.shared
// Keep the animation steady even when the window is not frontmost (App Nap would slow the timer).
let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "demo animation")
application.setActivationPolicy(.accessory)
let numbers = CommandLine.arguments.dropFirst().compactMap { Double($0) }
let origin = numbers.count >= 2 ? NSPoint(x: numbers[0], y: numbers[1]) : NSPoint(x: 200, y: 200)
let window = NSWindow(
    contentRect: NSRect(origin: origin, size: NSSize(width: 640, height: 360)),
    styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "Demo"
// A floating window stays where it is placed, even under Stage Manager.
window.level = .floating
let view = DemoView(frame: window.contentView!.bounds)
window.contentView = view
// "--backdrop" puts a neutral full-screen window behind the demo, so screenshots show nothing else.
if CommandLine.arguments.contains("--backdrop"), let screen = NSScreen.screens.first {
    let backdrop = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    backdrop.level = .floating
    backdrop.backgroundColor = NSColor(srgbRed: 0.80, green: 0.83, blue: 0.90, alpha: 1)
    backdrop.ignoresMouseEvents = true
    backdrop.orderFront(nil)
}
window.makeKeyAndOrderFront(nil)
application.activate(ignoringOtherApps: true)
Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { _ in view.advance() }
application.run()
