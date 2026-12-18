# Architecture

Gifwink is a Swift package with three targets.

| Target | Role |
|---|---|
| `GifwinkCore` | Everything that is not a window: capture, timeline, encoder, settings, shortcuts, localization, clipboard, file writing, brand drawing. No UI types besides `NSPasteboard`. |
| `Gifwink` | The menu bar app: selection overlay, control bar, popup, preview, settings, welcome window, command line modes. |
| `GifwinkCoreTests` | Unit tests for the core, written with Swift Testing. |

The core uses Swift 6 language mode. The UI target uses Swift 5 mode because AppKit delegates and SwiftUI bridges are not fully annotated yet.

## Recording flow

```
shortcut -> SelectionController -> HUD (ready) -> RecordingSession
                                                    |- FrameSource (ScreenCaptureKit)
                                                    |- RecordingTimeline (pause aware)
                                                    `- GIFEncoding (NativeGIFEncoder)
stop -> GIFFileWriter -> GIFClipboard -> ResultPopupController
```

`RecordingSession` is an actor. It pulls frames from a `FrameSource`, maps their timestamps through `RecordingTimeline` (which drops frames captured while paused and shifts later ones back), converts timeline times to GIF delays without drift, and feeds an encoder frame by frame. Encoding while recording keeps memory close to the size of the GIF.

The five contracts that let the pieces be tested apart are `FrameSource`, `GIFEncoding`, `SettingsStoring`, `ShortcutRegistering` and `ResultPresenting`.

## Decisions

### Capture with ScreenCaptureKit

`CGWindowListCreateImage` and `screencapture` are legacy paths. `SCStream` with `sourceRect` captures only the chosen region and can exclude the app's own windows by process id, so the selection frame and control bar never appear in a GIF.

### Our own GIF encoder

The encoder does median-cut quantization over a 5-5-5 histogram, optional Floyd-Steinberg dithering with a noise floor, per-frame local palettes, frame deltas (only the changed rectangle is written, unchanged pixels are transparent), and a standard variable-width LZW writer. `gifski` is AGPL and `libimagequant` is GPL, which would force the project off the MIT license. ImageIO is kept as a baseline in the tests; the measurements are printed by the quality tests.

### Pixel size follows points, not Retina pixels

A region of 640 x 360 points becomes a 640 x 360 pixel GIF at 100 percent. Four times the pixels would give much larger files for no visible gain in a GIF.

### Global shortcuts with the system hot key API

`RegisterEventHotKey` needs no Accessibility or Input Monitoring permission and reports when another app already owns a combination. Settings reads the enabled system shortcuts from the user's preferences, adds a built-in list of combinations that must never be taken, and requires Control, or Command together with Option or Shift.

### Clipboard

One pasteboard item carries the GIF bytes (`com.compuserve.gif`) and the file URL. An `NSImage` would be flattened to one frame. Chat apps and browsers usually read the bytes, Finder and attachment pickers read the URL.

### Localization in JSON

Strings live in `Locales/<code>.json`, keyed by the `L10nKey` enum. English is the fallback. Tests fail on a missing key, an unknown key or a changed placeholder, and a source scan fails if the UI target contains a string literal in a text position.

### Signing and the Screen Recording permission

macOS ties the permission to the app's code signature. An ad-hoc signature changes with every build, so the permission would be lost each time. `bundle/ensure-codesign-identity.sh` creates a self-signed certificate once, in its own keychain whose password is generated locally and never stored in the repository. Every build is signed with that certificate and the fixed bundle identifier, so the designated requirement stays `identifier "..." and certificate leaf = H"..."` across rebuilds.

The app is not sandboxed because ScreenCaptureKit capture and writing into a folder of the user's choice are the whole point. It uses the hardened runtime with no extra entitlements.

Gatekeeper rejects such a build (`spctl --assess` says rejected) because it is neither notarized nor signed with a Developer ID. That is expected and documented in the README.

### No Xcode requirement

Everything builds with the Command Line Tools. The universal binary is built per architecture and joined with `lipo`.
