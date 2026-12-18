import Testing

@testable import GifwinkCore

@Suite("Settings defaults")
struct SettingsDefaultsTests {
    @Test("Given default settings, when read, then fps is 15 and preset is balanced")
    func defaults() {
        let settings = AppSettings()
        #expect(settings.framesPerSecond == 15)
        #expect(settings.preset == .balanced)
        #expect(settings.effectiveOptions == QualityPreset.balanced.options)
    }

    @Test("Given an out-of-range fps, when settings are created, then fps is clamped to 5...30")
    func clampsFPS() {
        #expect(AppSettings(framesPerSecond: 1).framesPerSecond == 5)
        #expect(AppSettings(framesPerSecond: 99).framesPerSecond == 30)
    }

    @Test("Given advanced mode, when options are read, then advanced values win over the preset")
    func advancedWins() {
        let custom = EncodingOptions(colorCount: 32, dither: .strong, scalePercent: 50, changeTolerance: 5)
        let settings = AppSettings(preset: .best, useAdvanced: true, advanced: custom)
        #expect(settings.effectiveOptions == custom)
    }
}
