import Foundation

public enum ShortcutRejection: Equatable, Sendable {
    /// Needs Control, or Command together with Option or Shift.
    case missingModifier
    /// A system shortcut owns this combination.
    case reservedBySystem
    /// Both actions would share the same combination.
    case duplicate
}

/// Refuses combinations that would break other software or that other software already owns.
public struct ShortcutValidator: Sendable {
    /// Combinations macOS and common apps rely on; always rejected.
    public static let baselineReserved: Set<GlobalShortcut> = [
        GlobalShortcut(keyCode: KeyCode.q, modifiers: [.command]),
        GlobalShortcut(keyCode: KeyCode.w, modifiers: [.command]),
        GlobalShortcut(keyCode: KeyCode.tab, modifiers: [.command]),
        GlobalShortcut(keyCode: KeyCode.space, modifiers: [.command]),
        GlobalShortcut(keyCode: KeyCode.space, modifiers: [.control]),
        GlobalShortcut(keyCode: KeyCode.space, modifiers: [.control, .option]),
        GlobalShortcut(keyCode: KeyCode.space, modifiers: [.option, .command]),
        GlobalShortcut(keyCode: KeyCode.digit3, modifiers: [.shift, .command]),
        GlobalShortcut(keyCode: KeyCode.digit4, modifiers: [.shift, .command]),
        GlobalShortcut(keyCode: KeyCode.digit5, modifiers: [.shift, .command]),
        GlobalShortcut(keyCode: KeyCode.digit3, modifiers: [.control, .shift, .command]),
        GlobalShortcut(keyCode: KeyCode.digit4, modifiers: [.control, .shift, .command]),
        GlobalShortcut(keyCode: KeyCode.escape, modifiers: [.option, .command]),
        GlobalShortcut(keyCode: KeyCode.h, modifiers: [.command]),
        GlobalShortcut(keyCode: KeyCode.m, modifiers: [.command]),
        GlobalShortcut(keyCode: KeyCode.d, modifiers: [.option, .command]),
        GlobalShortcut(keyCode: KeyCode.d, modifiers: [.control, .command]),
    ]

    private let reserved: Set<GlobalShortcut>

    /// - Parameter systemShortcuts: enabled system shortcuts read from the user's preferences.
    public init(systemShortcuts: Set<GlobalShortcut> = []) {
        reserved = Self.baselineReserved.union(systemShortcuts)
    }

    public func validate(_ shortcut: GlobalShortcut, other: GlobalShortcut? = nil) -> ShortcutRejection? {
        let modifiers = shortcut.modifiers
        let hasControl = modifiers.contains(.control)
        let hasCommandPlus =
            modifiers.contains(.command)
            && (modifiers.contains(.option) || modifiers.contains(.shift))
        guard hasControl || hasCommandPlus else { return .missingModifier }
        if reserved.contains(shortcut) { return .reservedBySystem }
        if let other, other == shortcut { return .duplicate }
        return nil
    }
}

/// Decodes the system shortcut table (`com.apple.symbolichotkeys`).
public enum SystemShortcutReader {
    private static let appleSymbolicHotKeys = "AppleSymbolicHotKeys"
    private static let symbolicHotKeysDomain = "com.apple.symbolichotkeys"

    // NSEvent.ModifierFlags raw values, as stored in the table.
    private static let shiftFlag = 0x2_0000
    private static let controlFlag = 0x4_0000
    private static let optionFlag = 0x8_0000
    private static let commandFlag = 0x10_0000

    /// Enabled entries of the table as shortcuts. Entries with the "no key" code (65535) are skipped.
    public static func enabledShortcuts(from table: [String: Any]) -> Set<GlobalShortcut> {
        var result = Set<GlobalShortcut>()
        for case let entry as [String: Any] in table.values {
            guard (entry["enabled"] as? Bool) == true,
                let value = entry["value"] as? [String: Any],
                let parameters = value["parameters"] as? [Any], parameters.count >= 3,
                let keyCode = (parameters[1] as? NSNumber)?.intValue,
                let flags = (parameters[2] as? NSNumber)?.intValue,
                keyCode != 65535, keyCode >= 0
            else { continue }
            var modifiers = ShortcutModifiers()
            if flags & shiftFlag != 0 { modifiers.insert(.shift) }
            if flags & controlFlag != 0 { modifiers.insert(.control) }
            if flags & optionFlag != 0 { modifiers.insert(.option) }
            if flags & commandFlag != 0 { modifiers.insert(.command) }
            result.insert(GlobalShortcut(keyCode: UInt32(keyCode), modifiers: modifiers))
        }
        return result
    }

    public static func currentSystemShortcuts() -> Set<GlobalShortcut> {
        let value = CFPreferencesCopyAppValue(
            appleSymbolicHotKeys as CFString, symbolicHotKeysDomain as CFString)
        guard let table = value as? [String: Any] else { return [] }
        return enabledShortcuts(from: table)
    }
}
