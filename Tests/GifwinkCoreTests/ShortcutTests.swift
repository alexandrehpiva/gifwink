import Testing

@testable import GifwinkCore

@Suite("Shortcut validation")
struct ShortcutValidatorTests {
    private let validator = ShortcutValidator()

    @Test("Given the default shortcuts, when validated, then both are accepted")
    func defaultsAreAccepted() {
        #expect(validator.validate(.defaultCapture) == nil)
        #expect(validator.validate(.defaultPauseResume, other: .defaultCapture) == nil)
    }

    @Test("Given a key with no modifier, when validated, then it is rejected")
    func rejectsNoModifier() {
        #expect(validator.validate(GlobalShortcut(keyCode: KeyCode.g, modifiers: [])) == .missingModifier)
    }

    @Test("Given Shift or Option alone, when validated, then it is rejected because it types characters")
    func rejectsTypingModifiers() {
        #expect(
            validator.validate(GlobalShortcut(keyCode: KeyCode.g, modifiers: [.shift])) == .missingModifier)
        #expect(
            validator.validate(GlobalShortcut(keyCode: KeyCode.g, modifiers: [.option])) == .missingModifier
        )
        #expect(
            validator.validate(GlobalShortcut(keyCode: KeyCode.g, modifiers: [.option, .shift]))
                == .missingModifier)
        #expect(
            validator.validate(GlobalShortcut(keyCode: KeyCode.c, modifiers: [.command]))
                == .missingModifier)
    }

    @Test(
        "Given well-known system shortcuts, when validated, then they are rejected",
        arguments: [
            GlobalShortcut(keyCode: KeyCode.q, modifiers: [.command]),
            GlobalShortcut(keyCode: KeyCode.tab, modifiers: [.command]),
            GlobalShortcut(keyCode: KeyCode.space, modifiers: [.command]),
            GlobalShortcut(keyCode: KeyCode.digit3, modifiers: [.shift, .command]),
            GlobalShortcut(keyCode: KeyCode.digit4, modifiers: [.shift, .command]),
            GlobalShortcut(keyCode: KeyCode.digit5, modifiers: [.shift, .command]),
            GlobalShortcut(keyCode: KeyCode.space, modifiers: [.option, .command]),
            GlobalShortcut(keyCode: KeyCode.d, modifiers: [.option, .command]),
        ])
    func rejectsReserved(shortcut: GlobalShortcut) {
        #expect(validator.validate(shortcut) != nil)
    }

    @Test("Given both actions on the same keys, when validated, then the second is a duplicate")
    func rejectsDuplicates() {
        #expect(validator.validate(.defaultCapture, other: .defaultCapture) == .duplicate)
    }

    @Test("Given an extra system shortcut from preferences, when validated, then it is rejected too")
    func honoursSystemShortcuts() {
        let custom = GlobalShortcut(keyCode: KeyCode.k, modifiers: [.control, .command])
        let strict = ShortcutValidator(systemShortcuts: [custom])
        #expect(ShortcutValidator().validate(custom) == nil)
        #expect(strict.validate(custom) == .reservedBySystem)
    }

    @Test(
        "Given a system table with an enabled and a disabled entry, when decoded, then only the enabled one remains"
    )
    func decodesSystemTable() {
        let table: [String: Any] = [
            "64": [
                "enabled": true,
                "value": ["parameters": [32, 49, 1_048_576], "type": "standard"],
            ],
            "65": [
                "enabled": false,
                "value": ["parameters": [32, 49, 1_572_864], "type": "standard"],
            ],
            "79": [
                "enabled": true,
                "value": ["parameters": [65535, 123, 8_650_752], "type": "standard"],
            ],
        ]
        let decoded = SystemShortcutReader.enabledShortcuts(from: table)
        #expect(
            decoded == [
                GlobalShortcut(keyCode: KeyCode.space, modifiers: [.command]),
                GlobalShortcut(keyCode: 123, modifiers: [.control]),
            ])
    }

    @Test("Given the shortcut Control-Option-Command-G, when shown, then the label lists the glyphs in order")
    func displayString() {
        #expect(GlobalShortcut.defaultCapture.displayString == "\u{2303}\u{2325}\u{2318}G")
    }
}
