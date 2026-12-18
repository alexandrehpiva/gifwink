# Gifwink

A small macOS menu bar app that records part of your screen as a GIF. Press a shortcut, drag a rectangle, record, stop. The GIF is saved to a folder and copied to the clipboard, so you can paste it into a chat message, an issue or a document right away.

![Gifwink recording a demo window](docs/demo.gif)

It is meant for short things: a bug report, a doc page, a quick demo. If you know LICEcap, the idea is the same. Gifwink adds a global shortcut you can change, a clear pause and resume, a result popup, and a modern look. It does not share any code with LICEcap.

## Features

- Global shortcut to start (default Control-Option-Command-G). The same shortcut stops the recording. A second shortcut pauses and resumes (default Control-Option-Command-P). Both can be changed in Settings; Gifwink refuses combinations that macOS or common apps already use and tells you when another app owns the one you picked.
- Draw the capture rectangle, then move or resize it with the mouse or the arrow keys. The output size in pixels is shown while you draw.
- Record, pause, resume and stop from a floating control bar. Paused time is cut out of the GIF, so there is no frozen stretch and no repeated frame.
- Settings for frame rate (5 to 30 fps), quality (Small, Balanced, Best, or fine control over colors, dithering and size), the pointer, the save folder and the language.
- When you stop, the GIF is copied to the clipboard (as a GIF and as a file) and a card appears at the right edge of the screen. Click it to open a preview with Copy, Show in Finder, Save As and Delete. Drag it into any app as a file. It fades away on its own after a few seconds and waits while the pointer is on it.
- English and Brazilian Portuguese, following the system language, with a manual choice in Settings.
- Respects Reduce Motion and Reduce Transparency. Controls have VoiceOver labels.
- No network access, no analytics, no accounts. See [docs/privacy.md](docs/privacy.md).

## Install

Download `Gifwink-<version>.dmg` (or the `.zip`) from the Releases page, drag Gifwink to Applications and open it.

The app is signed with a self-made certificate and is not notarized by Apple, because that needs a paid developer account. Because of that, macOS blocks the first launch of a downloaded copy. To open it anyway:

1. Try to open Gifwink once, then dismiss the warning.
2. Open System Settings, Privacy & Security, scroll down and click Open Anyway next to Gifwink.

Or remove the download flag from a terminal: `xattr -dr com.apple.quarantine /Applications/Gifwink.app`.

Gifwink needs the Screen Recording permission. The welcome window walks you through it. After you allow it, quit and reopen the app once. On recent macOS versions the system can ask you to confirm Screen Recording again from time to time; that prompt comes from macOS, not from Gifwink.

Requires macOS 14 or later. Apple silicon and Intel builds are in the same download.

## Shortcuts

| Action | Default | Notes |
|---|---|---|
| Start selection, start recording (Return), stop | Control-Option-Command-G | Configurable |
| Pause or resume | Control-Option-Command-P | Configurable |
| Cancel selection | Esc | |
| Nudge the rectangle | Arrow keys (Shift for 10 px) | |

Gifwink checks your choice against the shortcuts listed in the system preferences. Shortcuts that other apps register cannot be listed in advance; if one of them already owns your combination, Settings shows a warning and keeps the previous shortcut.

## Languages

The interface strings live in `Sources/GifwinkCore/Locales/<code>.json`. To add a language, copy `en-US.json`, translate the values, add the code to `LocaleCatalog.supportedCodes` and to `LanguageChoice`, and run `make test`. A test fails if a key is missing or if a placeholder differs from the English text.

## Build from source

You need macOS 14 or later and a Swift 6 toolchain (the Command Line Tools are enough; Xcode is not required).

```sh
make test        # unit tests
make lint        # swift-format in strict mode
make app         # build/Gifwink.app, signed with a local identity
make install     # install into ~/Applications
make release     # universal .dmg and .zip in dist/
make brand       # regenerate the icon, menu bar glyphs and installer background
```

The first build creates a self-signed code-signing certificate in its own keychain and asks macOS once to trust it. Keeping the same certificate across builds is what lets macOS remember the Screen Recording permission after you rebuild. See [docs/architecture.md](docs/architecture.md).

Useful diagnostics:

```sh
Gifwink.app/Contents/MacOS/Gifwink --check
Gifwink.app/Contents/MacOS/Gifwink --capture-rate 4 0 0 640 360 15
```

`--check` prints whether Screen Recording is allowed. `--capture-rate` reports how many frames the system delivers for a region.

## Contributing

Issues and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first. Security reports go through [SECURITY.md](SECURITY.md).

## License

MIT. See [LICENSE](LICENSE). Gifwink uses only Apple frameworks and no third-party code.
