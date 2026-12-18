# Brand

## Name

Gifwink. Short, says what it makes (GIF) and hints at the friendly wink in the mark. Alternatives considered: Gifmint and Flickcap. Before the first release, GitHub, the Mac App Store and Homebrew were searched for an existing project with the same name and none was found. A trademark search was not done.

## Tagline

Record a corner of your screen. Paste the GIF.

## Who it is for

People who write documentation, file bug reports or record quick demos and want a GIF in the clipboard in two steps. It is different from LICEcap by its modern look, a result popup, a configurable shortcut and a clearer pause and resume.

## Voice

Plain and short. Say what happened and what to do next. No jargon, no exclamation marks.

## Mark

A capture frame (four corner brackets) around a winking face: a red record dot for one eye, an arch for the closed eye, a smile. It reads as "screen capture" and as "wink" at once. The tile uses a deep indigo to near-black gradient so the white strokes and the red dot carry the shape at small sizes. The menu bar glyph is the same mark as a template image, with a red variant while recording.

All art is drawn in `Sources/GifwinkCore/BrandArt.swift` and rendered by `make brand`: the full icon set and `.icns`, the menu bar glyphs and the installer background.

## Color

| Role | Light | Dark |
|---|---|---|
| Text | `#0F172A` | `#F8FAFC` |
| Secondary text | `#475569` | `#94A3B8` |
| Surface | `#FFFFFF` | `#0E1223` |
| Raised surface | `#F1F5F9` | `#1A1E2F` |
| Recording | `#DC2626` | `#EF4444` |
| Recording button fill (white text) | `#DC2626` | `#DC2626` |
| Accent | `#2563EB` | `#60A5FA` |
| Paused | `#B45309` | `#FBBF24` |
| Hairline (decorative) | `#CBD5E1` | `#334155` |

Measured contrast (WCAG formula):

| Pair | Ratio |
|---|---|
| Text on surface, light / dark | 17.9 / 17.8 |
| Secondary text on surface, light / dark | 7.6 / 7.3 |
| Recording red on surface, light / dark | 4.8 / 4.9 |
| White on recording button fill | 4.8 |
| Accent on surface, light / dark | 5.2 / 7.3 |
| Paused amber on surface, light / dark | 5.0 / 11.1 |

Text pairs meet 4.5:1. Hairlines (1.5 and 1.8) only separate areas and never carry information alone; the state is also written in words.

## Type

System fonts: SF Pro for text, SF Pro Rounded for the control bar and headings, tabular digits for times and sizes.

## Motion

Short and useful. The popup slides in with a brief spring and the preview fades. With Reduce Motion on, every transition becomes a 0.12 second fade. The red dot does not pulse.
