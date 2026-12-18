import Foundation

/// Modifier bit values match the Carbon constants used by `RegisterEventHotKey`.
public struct ShortcutModifiers: OptionSet, Codable, Sendable, Hashable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let command = ShortcutModifiers(rawValue: 1 << 8)
    public static let shift = ShortcutModifiers(rawValue: 1 << 9)
    public static let option = ShortcutModifiers(rawValue: 1 << 11)
    public static let control = ShortcutModifiers(rawValue: 1 << 12)
}

public struct GlobalShortcut: Codable, Equatable, Sendable, Hashable {
    /// Virtual key code (`kVK_*`), layout independent.
    public var keyCode: UInt32
    public var modifiers: ShortcutModifiers

    public init(keyCode: UInt32, modifiers: ShortcutModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Control-Option-Command-G.
    public static let defaultCapture = GlobalShortcut(
        keyCode: KeyCode.g, modifiers: [.control, .option, .command])
    /// Control-Option-Command-P.
    public static let defaultPauseResume = GlobalShortcut(
        keyCode: KeyCode.p, modifiers: [.control, .option, .command])

    /// Human readable form such as "⌃⌥⌘G".
    public var displayString: String {
        var text = ""
        if modifiers.contains(.control) { text += "\u{2303}" }
        if modifiers.contains(.option) { text += "\u{2325}" }
        if modifiers.contains(.shift) { text += "\u{21E7}" }
        if modifiers.contains(.command) { text += "\u{2318}" }
        return text + (KeyCode.label(for: keyCode) ?? "#\(keyCode)")
    }
}

/// The few virtual key codes the app names itself (ANSI layout positions).
public enum KeyCode {
    public static let a: UInt32 = 0x00
    public static let s: UInt32 = 0x01
    public static let d: UInt32 = 0x02
    public static let f: UInt32 = 0x03
    public static let h: UInt32 = 0x04
    public static let g: UInt32 = 0x05
    public static let z: UInt32 = 0x06
    public static let x: UInt32 = 0x07
    public static let c: UInt32 = 0x08
    public static let v: UInt32 = 0x09
    public static let b: UInt32 = 0x0B
    public static let q: UInt32 = 0x0C
    public static let w: UInt32 = 0x0D
    public static let e: UInt32 = 0x0E
    public static let r: UInt32 = 0x0F
    public static let y: UInt32 = 0x10
    public static let t: UInt32 = 0x11
    public static let o: UInt32 = 0x1F
    public static let u: UInt32 = 0x20
    public static let i: UInt32 = 0x22
    public static let p: UInt32 = 0x23
    public static let l: UInt32 = 0x25
    public static let j: UInt32 = 0x26
    public static let k: UInt32 = 0x28
    public static let n: UInt32 = 0x2D
    public static let m: UInt32 = 0x2E
    public static let space: UInt32 = 0x31
    public static let tab: UInt32 = 0x30
    public static let escape: UInt32 = 0x35
    public static let returnKey: UInt32 = 0x24
    public static let digit3: UInt32 = 0x14
    public static let digit4: UInt32 = 0x15
    public static let digit5: UInt32 = 0x17

    private static let labels: [UInt32: String] = [
        a: "A", s: "S", d: "D", f: "F", h: "H", g: "G", z: "Z", x: "X", c: "C", v: "V", b: "B",
        q: "Q", w: "W", e: "E", r: "R", y: "Y", t: "T", o: "O", u: "U", i: "I", p: "P", l: "L",
        j: "J", k: "K", n: "N", m: "M", space: "Space", tab: "Tab", escape: "Esc",
        returnKey: "Return", digit3: "3", digit4: "4", digit5: "5",
        0x12: "1", 0x13: "2", 0x16: "6", 0x1A: "7", 0x1C: "8", 0x19: "9", 0x1D: "0",
        0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6", 0x62: "F7",
        0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12",
    ]

    public static func label(for keyCode: UInt32) -> String? { labels[keyCode] }
}

public enum ShortcutError: Error, Equatable, Sendable {
    case alreadyInUse
    case registrationFailed(Int32)
}
