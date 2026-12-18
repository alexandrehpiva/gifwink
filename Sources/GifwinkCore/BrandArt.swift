import CoreGraphics
import CoreText
import Foundation

/// The Gifwink mark, drawn with Core Graphics so every asset (app icon, menu bar glyph, installer
/// background) comes from one description and can be regenerated with `make brand`.
///
/// The mark is a capture frame (four corner brackets) around a winking face: a red record dot for one
/// eye, an arched line for the closed eye, and a smile.
public enum BrandArt {
    // Brand palette. See docs/brand.md for the contrast measurements.
    public static let nightTop = CGColor(srgbRed: 0.192, green: 0.180, blue: 0.506, alpha: 1)  // #312E81
    public static let nightBottom = CGColor(srgbRed: 0.043, green: 0.063, blue: 0.125, alpha: 1)  // #0B1020
    public static let recordLight = CGColor(srgbRed: 1.0, green: 0.42, blue: 0.48, alpha: 1)  // #FF6B7A
    public static let recordDeep = CGColor(srgbRed: 0.882, green: 0.114, blue: 0.282, alpha: 1)  // #E11D48
    public static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    private static let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

    // MARK: App icon

    /// Draws the app icon into a square canvas of `size` points (the macOS icon grid leaves a margin
    /// around the 824-unit tile, so the artwork is smaller than the canvas).
    public static func drawAppIcon(in context: CGContext, size: CGFloat) {
        let unit = size / 1024
        context.saveGState()
        context.scaleBy(x: unit, y: unit)

        let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = CGPath(
            roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -14), blur: 30,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.38))
        context.addPath(shape)
        context.setFillColor(nightBottom)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(shape)
        context.clip()
        let gradient = CGGradient(
            colorsSpace: rgb, colors: [nightTop, nightBottom] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 330, y: 924), end: CGPoint(x: 700, y: 100),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        let glow = CGGradient(
            colorsSpace: rgb,
            colors: [
                CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.16),
                CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0),
            ] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(
            glow, startCenter: CGPoint(x: 330, y: 860), startRadius: 0,
            endCenter: CGPoint(x: 330, y: 860), endRadius: 520, options: [])
        context.restoreGState()

        context.saveGState()
        context.addPath(shape)
        context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.12))
        context.setLineWidth(3)
        context.strokePath()
        context.restoreGState()

        drawMark(in: context, center: CGPoint(x: 512, y: 512), scale: 1, style: .color)
        context.restoreGState()
    }

    // MARK: Menu bar glyph

    public enum GlyphState: Sendable {
        /// Monochrome, for use as a template image.
        case template
        /// Red dot variant shown while recording (not a template).
        case recording
    }

    public static func drawMenuBarGlyph(in context: CGContext, size: CGFloat, state: GlyphState) {
        let scale = size / 520
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        switch state {
        case .template:
            drawMark(in: context, center: CGPoint(x: 260, y: 260), scale: 1.12, style: .template)
        case .recording:
            drawMark(in: context, center: CGPoint(x: 260, y: 260), scale: 1.12, style: .recording)
        }
        context.restoreGState()
    }

    // MARK: Shared mark

    private enum MarkStyle { case color, template, recording }

    /// The mark in a 520 x 460 box centered on `center`. `scale` grows or shrinks the whole mark.
    private static func drawMark(in context: CGContext, center: CGPoint, scale: CGFloat, style: MarkStyle) {
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: scale, y: scale)

        let ink: CGColor =
            switch style {
            case .color: white
            case .template: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
            case .recording: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95)
            }
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Capture frame: four corner brackets.
        let halfWidth: CGFloat = 250
        let halfHeight: CGFloat = 205
        let arm: CGFloat = 112
        context.setStrokeColor(ink)
        context.setLineWidth(style == .color ? 40 : 46)
        for (signX, signY) in [(-1.0, 1.0), (1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)] {
            let cornerX = signX * halfWidth
            let cornerY = signY * halfHeight
            context.move(to: CGPoint(x: cornerX - signX * arm, y: cornerY))
            context.addLine(to: CGPoint(x: cornerX, y: cornerY))
            context.addLine(to: CGPoint(x: cornerX, y: cornerY - signY * arm))
            context.strokePath()
        }

        // Open eye: the record dot.
        let eyeCenter = CGPoint(x: -88, y: 38)
        let eyeRadius: CGFloat = 54
        switch style {
        case .color, .recording:
            context.saveGState()
            context.setShadow(
                offset: .zero, blur: 34, color: CGColor(srgbRed: 1, green: 0.18, blue: 0.3, alpha: 0.7))
            context.setFillColor(recordDeep)
            context.fillEllipse(in: CGRect(center: eyeCenter, radius: eyeRadius))
            context.restoreGState()
            context.saveGState()
            context.addEllipse(in: CGRect(center: eyeCenter, radius: eyeRadius))
            context.clip()
            let dot = CGGradient(
                colorsSpace: rgb, colors: [recordLight, recordDeep] as CFArray, locations: [0, 1])!
            context.drawLinearGradient(
                dot, start: CGPoint(x: eyeCenter.x - 20, y: eyeCenter.y + eyeRadius),
                end: CGPoint(x: eyeCenter.x + 20, y: eyeCenter.y - eyeRadius), options: [])
            context.restoreGState()
        case .template:
            context.setFillColor(ink)
            context.fillEllipse(in: CGRect(center: eyeCenter, radius: eyeRadius + 4))
        }

        // Closed eye: the wink, an arch.
        context.setStrokeColor(ink)
        context.setLineWidth(style == .color ? 36 : 44)
        context.move(to: CGPoint(x: 42, y: 30))
        context.addQuadCurve(to: CGPoint(x: 146, y: 30), control: CGPoint(x: 94, y: 112))
        context.strokePath()

        // Smile.
        context.setLineWidth(style == .color ? 32 : 40)
        context.move(to: CGPoint(x: -112, y: -70))
        context.addQuadCurve(to: CGPoint(x: 112, y: -70), control: CGPoint(x: 0, y: -176))
        context.strokePath()

        context.restoreGState()
    }

    // MARK: Installer background

    /// Installer window background, in points (the caller picks the pixel scale).
    public static func drawInstallerBackground(
        in context: CGContext, size: CGSize, headline: String, subline: String
    ) {
        let gradient = CGGradient(
            colorsSpace: rgb, colors: [nightTop, nightBottom] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        // Arrow between the two icon slots (slots are centered at 170 and 490, y = 190 from the top).
        let arrowY = size.height - 190
        context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85))
        context.setLineWidth(6)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineDash(phase: 0, lengths: [1, 14])
        context.move(to: CGPoint(x: 245, y: arrowY))
        context.addLine(to: CGPoint(x: 395, y: arrowY))
        context.strokePath()
        context.setLineDash(phase: 0, lengths: [])
        context.setLineWidth(8)
        context.move(to: CGPoint(x: 384, y: arrowY + 16))
        context.addLine(to: CGPoint(x: 410, y: arrowY))
        context.addLine(to: CGPoint(x: 384, y: arrowY - 16))
        context.strokePath()

        drawCentered(
            headline, in: context, y: size.height - 62, width: size.width, fontSize: 22, weight: 0.4,
            alpha: 1)
        drawCentered(
            subline, in: context, y: size.height - 92, width: size.width, fontSize: 13, weight: 0,
            alpha: 0.72)
    }

    private static func drawCentered(
        _ text: String, in context: CGContext, y: CGFloat, width: CGFloat, fontSize: CGFloat, weight: CGFloat,
        alpha: CGFloat
    ) {
        let traits = [kCTFontWeightTrait: weight] as CFDictionary
        let descriptor = CTFontDescriptorCreateWithAttributes(
            [kCTFontTraitsAttribute: traits] as CFDictionary)
        let base = CTFontCreateUIFontForLanguage(.system, fontSize, nil)!
        let font = CTFontCreateCopyWithAttributes(base, fontSize, nil, descriptor)
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha),
        ]
        let line = CTLineCreateWithAttributedString(
            CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary))
        let bounds = CTLineGetBoundsWithOptions(line, [])
        context.textPosition = CGPoint(x: (width - bounds.width) / 2, y: y)
        CTLineDraw(line, context)
    }
}

extension CGRect {
    fileprivate init(center: CGPoint, radius: CGFloat) {
        self.init(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }
}
