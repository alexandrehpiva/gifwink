import AppKit
import SwiftUI

/// Semantic design tokens. Views ask for a role ("recording", "surface"), never for a raw color.
enum Theme {
    enum Palette {
        static let recording = dynamic(light: 0xDC2626, dark: 0xEF4444)
        /// Fill behind white text: the same in both appearances, because white on the lighter dark-mode red misses 4.5:1.
        static let recordingFill = NSColor(hex: 0xDC2626)
        static let accent = dynamic(light: 0x2563EB, dark: 0x60A5FA)
        static let surface = dynamic(light: 0xFFFFFF, dark: 0x0E1223)
        static let surfaceRaised = dynamic(light: 0xF1F5F9, dark: 0x1A1E2F)
        static let textPrimary = dynamic(light: 0x0F172A, dark: 0xF8FAFC)
        static let textSecondary = dynamic(light: 0x475569, dark: 0x94A3B8)
        static let hairline = dynamic(light: 0xCBD5E1, dark: 0x334155)
        static let onRecording = NSColor.white
        static let selectionDim = NSColor.black.withAlphaComponent(0.38)
        static let paused = dynamic(light: 0xB45309, dark: 0xFBBF24)
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    enum Radius {
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
    }

    /// Smallest comfortable click target.
    static let minimumTarget: CGFloat = 44

    enum Motion {
        static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        static var solidSurfaces: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
        static let fadeDuration: TimeInterval = 0.18
        static let quickFade: TimeInterval = 0.12
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        }
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    static let recording = Color(nsColor: Theme.Palette.recording)
    static let recordingFill = Color(nsColor: Theme.Palette.recordingFill)
    static let brandAccent = Color(nsColor: Theme.Palette.accent)
    static let surface = Color(nsColor: Theme.Palette.surface)
    static let surfaceRaised = Color(nsColor: Theme.Palette.surfaceRaised)
    static let textPrimary = Color(nsColor: Theme.Palette.textPrimary)
    static let textSecondary = Color(nsColor: Theme.Palette.textSecondary)
    static let hairline = Color(nsColor: Theme.Palette.hairline)
    static let pausedTint = Color(nsColor: Theme.Palette.paused)
}
