import AppKit
import GifwinkCore
import SwiftUI

/// A field that records a key combination instead of typing text.
struct ShortcutRecorder: NSViewRepresentable {
    let shortcut: GlobalShortcut
    let promptText: String
    let listeningText: String
    let accessibilityText: String
    let onCapture: (GlobalShortcut) -> Void

    func makeNSView(context: Context) -> RecorderView {
        let view = RecorderView()
        view.onCapture = onCapture
        return view
    }

    func updateNSView(_ view: RecorderView, context: Context) {
        view.shortcut = shortcut
        view.promptText = promptText
        view.listeningText = listeningText
        view.onCapture = onCapture
        let spoken = [accessibilityText, shortcut.displayString].joined(separator: ", ")
        view.setAccessibilityLabel(spoken)
        view.needsDisplay = true
    }

    final class RecorderView: NSView {
        var shortcut = GlobalShortcut.defaultCapture
        var promptText = ""
        var listeningText = ""
        var onCapture: ((GlobalShortcut) -> Void)?
        private var listening = false {
            didSet { needsDisplay = true }
        }

        override var acceptsFirstResponder: Bool { true }
        override var intrinsicContentSize: NSSize { NSSize(width: 190, height: Theme.minimumTarget) }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            focusRingType = .exterior
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override func draw(_ dirtyRect: NSRect) {
            let rect = bounds.insetBy(dx: 1, dy: 1)
            let path = NSBezierPath(
                roundedRect: rect, xRadius: Theme.Radius.small, yRadius: Theme.Radius.small)
            Theme.Palette.surfaceRaised.setFill()
            path.fill()
            (listening ? Theme.Palette.accent : Theme.Palette.hairline).setStroke()
            path.lineWidth = listening ? 2 : 1
            path.stroke()

            let text = listening ? listeningText : shortcut.displayString
            let font: NSFont =
                listening ? .systemFont(ofSize: 13) : .monospacedSystemFont(ofSize: 15, weight: .medium)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: listening ? Theme.Palette.textSecondary : Theme.Palette.textPrimary,
            ]
            let size = (text as NSString).size(withAttributes: attributes)
            (text as NSString).draw(
                at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
                withAttributes: attributes)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            listening = true
        }

        override func becomeFirstResponder() -> Bool { true }

        override func resignFirstResponder() -> Bool {
            listening = false
            return true
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard listening else { return false }
            handle(event)
            return true
        }

        override func keyDown(with event: NSEvent) {
            guard listening else {
                super.keyDown(with: event)
                return
            }
            handle(event)
        }

        override func accessibilityPerformPress() -> Bool {
            window?.makeFirstResponder(self)
            listening = true
            return true
        }

        private func handle(_ event: NSEvent) {
            if event.keyCode == 53 {
                listening = false
                return
            }
            var modifiers = ShortcutModifiers()
            let flags = event.modifierFlags
            if flags.contains(.command) { modifiers.insert(.command) }
            if flags.contains(.shift) { modifiers.insert(.shift) }
            if flags.contains(.option) { modifiers.insert(.option) }
            if flags.contains(.control) { modifiers.insert(.control) }
            listening = false
            onCapture?(GlobalShortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers))
        }
    }
}
