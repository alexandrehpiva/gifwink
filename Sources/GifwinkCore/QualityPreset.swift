import Foundation

/// How strongly the encoder dithers when it reduces a frame to a palette.
public enum DitherLevel: String, Codable, CaseIterable, Sendable {
    case off
    case light
    case strong

    /// Fraction of the quantization error that is pushed to neighbouring pixels.
    public var errorWeight: Double {
        switch self {
        case .off: 0
        case .light: 0.5
        case .strong: 1
        }
    }
}

/// Encoder tuning. Everything the quality presets and the advanced controls can change.
public struct EncodingOptions: Codable, Equatable, Sendable {
    public static let colorRange = 16...256
    public static let scaleChoices = [100, 75, 50]

    /// Palette size per frame (16...256).
    public var colorCount: Int
    public var dither: DitherLevel
    /// Output size as a percentage of the selected region (100, 75 or 50).
    public var scalePercent: Int
    /// Largest per-channel difference (0...255) still treated as "unchanged" between frames.
    public var changeTolerance: Int
    /// GIF repeat count. 0 means loop forever.
    public var loopCount: Int

    public init(
        colorCount: Int,
        dither: DitherLevel,
        scalePercent: Int,
        changeTolerance: Int,
        loopCount: Int = 0
    ) {
        self.colorCount = min(max(colorCount, Self.colorRange.lowerBound), Self.colorRange.upperBound)
        self.dither = dither
        self.scalePercent = Self.scaleChoices.contains(scalePercent) ? scalePercent : 100
        self.changeTolerance = min(max(changeTolerance, 0), 255)
        self.loopCount = max(loopCount, 0)
    }
}

/// The three named quality levels shown in Settings.
public enum QualityPreset: String, Codable, CaseIterable, Sendable {
    case small
    case balanced
    case best

    public var options: EncodingOptions {
        switch self {
        case .small:
            EncodingOptions(colorCount: 64, dither: .off, scalePercent: 75, changeTolerance: 8)
        case .balanced:
            EncodingOptions(colorCount: 128, dither: .light, scalePercent: 100, changeTolerance: 3)
        case .best:
            EncodingOptions(colorCount: 256, dither: .light, scalePercent: 100, changeTolerance: 0)
        }
    }
}
