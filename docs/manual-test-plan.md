# Manual test plan

Capture, the overlay and the popup need a real screen. Run these before a release, in English and Brazilian Portuguese, in light and dark appearance. A neutral target is provided: `swift scripts/demo-window.swift` opens an animated window with no personal content (add `--backdrop` to hide everything else on the primary display).

| Step | Expected |
|---|---|
| Press the capture shortcut | All displays dim; a hint appears; the cursor is a crosshair |
| Drag a rectangle | A border, eight handles and a size label in pixels |
| Move, resize with handles, nudge with arrow keys | The rectangle follows; it never leaves its display or shrinks below 32 points |
| Press Esc | The overlay closes and nothing is recorded |
| Press Return (or Record) | The overlay closes, a red frame surrounds the area, the control bar shows the time |
| Pause, then resume | The bar shows Paused with an amber dot, then Recording again; the frame turns dashed while paused |
| Stop | A popup appears at the bottom right with an animated thumbnail, size, duration and fps |
| Leave the popup alone | It fades after about four seconds |
| Hover the popup | It stays; after the pointer leaves it stays about a second and a half more |
| Click the popup | The preview window opens |
| Drag the popup into Finder | A copy of the GIF is created |
| Paste in Finder, a browser file field, a chat app | The GIF arrives |
| Open the GIF | Frames match what was on screen; no control bar or frame is visible |
| Settings: change fps, preset, folder, shortcut, language | Values persist after restart; the language changes immediately |
| Try shortcut Command-Q or Shift-Command-4 | Refused with a message |
| Reduce Motion on | The popup fades instead of sliding |
| Reduce Transparency on | The control bar and popup are solid |
| VoiceOver on | Every control has a label; the popup announces the copied GIF |
| Revoke Screen Recording, start a capture | The welcome window explains how to allow it |
