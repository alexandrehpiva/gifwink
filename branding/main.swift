import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders every brand asset from BrandArt.swift.
// Usage: render-brand <output-directory>

func makeContext(width: Int, height: Int) -> CGContext {
    CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func writePNG(_ context: CGContext, to url: URL, dpi: Double = 72) {
    guard let image = context.makeImage(),
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fatalError("cannot write \(url.path)") }
    let properties: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { fatalError("cannot finalize \(url.path)") }
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: render-brand <output-directory>\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let iconset = output.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let iconSizes: [(points: Int, scale: Int)] = [
    (16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2),
]
for entry in iconSizes {
    let pixels = entry.points * entry.scale
    let context = makeContext(width: pixels, height: pixels)
    BrandArt.drawAppIcon(in: context, size: CGFloat(pixels))
    let suffix = entry.scale == 1 ? "" : "@2x"
    writePNG(context, to: iconset.appendingPathComponent("icon_\(entry.points)x\(entry.points)\(suffix).png"))
}

for (name, state) in [("MenuBarTemplate", BrandArt.GlyphState.template), ("MenuBarRecording", .recording)] {
    for scale in [1, 2] {
        let pixels = 18 * scale
        let context = makeContext(width: pixels, height: pixels)
        BrandArt.drawMenuBarGlyph(in: context, size: CGFloat(pixels), state: state)
        let suffix = scale == 1 ? "" : "@2x"
        writePNG(context, to: output.appendingPathComponent("\(name)\(suffix).png"), dpi: 72 * Double(scale))
    }
}

let backgroundScale = 2
let background = makeContext(width: 660 * backgroundScale, height: 400 * backgroundScale)
background.scaleBy(x: CGFloat(backgroundScale), y: CGFloat(backgroundScale))
BrandArt.drawInstallerBackground(
    in: background, size: CGSize(width: 660, height: 400), headline: "Drag Gifwink to Applications",
    subline: "Then open it from Applications and allow Screen Recording when asked.")
writePNG(background, to: output.appendingPathComponent("background.png"), dpi: 144)
print("brand assets written to \(output.path)")
