# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.3]

### Added

- A discreet trash button on the recording bar discards the take in progress: nothing is encoded, saved or copied.

## [0.1.2]

### Fixed

- The app no longer quits when you cancel the area selection and then move the mouse. The selection windows are now fully torn down on cancel.

## [0.1.1]

### Fixed

- Opening the app again while it is already running now opens Settings, so it stays reachable when macOS hides the menu bar icon because the bar is full.

## [0.1.0]

First release.

### Added

- Menu bar app that records a screen region to a GIF with ScreenCaptureKit.
- Global shortcuts for start/stop and for pause/resume, configurable and validated.
- Selection overlay with move, resize, keyboard nudging and a live size label.
- Floating control bar with record, pause, resume and stop.
- GIF encoder written for this project: median-cut palettes, optional dithering, frame deltas with transparency, LZW, infinite loop.
- Quality presets (Small, Balanced, Best) and advanced controls.
- Result popup, preview window, clipboard copy as GIF and file.
- English and Brazilian Portuguese interface.
- Welcome window for the Screen Recording permission.
