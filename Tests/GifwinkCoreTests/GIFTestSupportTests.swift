import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import GifwinkCore

// MARK: Reference LZW decoder (independent of the encoder, string-table based)

enum ReferenceLZW {
    /// Decodes a packed GIF LZW stream. Returns `nil` when the stream is malformed.
    static func decode(_ data: [UInt8], minimumCodeSize: Int) -> [UInt8]? {
        let clearCode = 1 << minimumCodeSize
        let endCode = clearCode + 1
        var table = initialTable(clearCode: clearCode)
        var codeSize = minimumCodeSize + 1
        var previous: [UInt8]?
        var result = [UInt8]()
        var bitPosition = 0
        let totalBits = data.count * 8

        while bitPosition + codeSize <= totalBits {
            var code = 0
            for bit in 0..<codeSize {
                let position = bitPosition + bit
                if data[position / 8] >> UInt8(position % 8) & 1 == 1 { code |= 1 << bit }
            }
            bitPosition += codeSize

            if code == clearCode {
                table = initialTable(clearCode: clearCode)
                codeSize = minimumCodeSize + 1
                previous = nil
                continue
            }
            if code == endCode { return result }

            let entry: [UInt8]
            if code < table.count {
                entry = table[code]
            } else if code == table.count, let previous {
                entry = previous + [previous[0]]
            } else {
                return nil
            }
            result += entry
            if let previous, table.count < 4096 {
                table.append(previous + [entry[0]])
            }
            previous = entry
            if table.count == 1 << codeSize && codeSize < 12 { codeSize += 1 }
        }
        return nil
    }

    private static func initialTable(clearCode: Int) -> [[UInt8]] {
        var table = [[UInt8]]()
        for value in 0..<clearCode { table.append([UInt8(truncatingIfNeeded: value)]) }
        table.append([])  // clear code
        table.append([])  // end code
        return table
    }
}

// MARK: Minimal GIF structure parser (independent of the encoder)

struct ParsedGIFFrame {
    var left: Int
    var top: Int
    var width: Int
    var height: Int
    var delay: Int
    var disposal: Int
    var transparentIndex: Int?
    var localTableEntries: Int
    var minimumCodeSize: Int
    var lzwBytes: [UInt8]
}

struct ParsedGIF {
    var signature: String
    var width: Int
    var height: Int
    var hasGlobalTable: Bool
    var loopCount: Int?
    var frames: [ParsedFrameAlias]
    var endsWithTrailer: Bool

    typealias ParsedFrameAlias = ParsedGIFFrame

    init?(_ bytes: [UInt8]) {
        var cursor = 0
        func byte() -> Int? {
            guard cursor < bytes.count else { return nil }
            defer { cursor += 1 }
            return Int(bytes[cursor])
        }
        func word() -> Int? {
            guard let low = byte(), let high = byte() else { return nil }
            return low | high << 8
        }
        func subBlocks() -> [UInt8]? {
            var collected = [UInt8]()
            while true {
                guard let length = byte() else { return nil }
                if length == 0 { return collected }
                guard cursor + length <= bytes.count else { return nil }
                collected += bytes[cursor..<cursor + length]
                cursor += length
            }
        }

        guard bytes.count >= 13 else { return nil }
        signature = String(decoding: bytes[0..<6], as: UTF8.self)
        cursor = 6
        guard let width = word(), let height = word(), let flags = byte(), byte() != nil, byte() != nil
        else { return nil }
        self.width = width
        self.height = height
        hasGlobalTable = flags & 0x80 != 0
        if hasGlobalTable { cursor += 3 * (1 << ((flags & 7) + 1)) }
        frames = []
        loopCount = nil
        endsWithTrailer = false

        var pendingDelay = 0
        var pendingDisposal = 0
        var pendingTransparent: Int?
        while let marker = byte() {
            switch marker {
            case 0x3B:
                endsWithTrailer = cursor == bytes.count
                return
            case 0x21:
                guard let label = byte() else { return nil }
                if label == 0xF9 {
                    guard byte() == 4, let packed = byte(), let delay = word(), let index = byte(),
                        byte() == 0
                    else { return nil }
                    pendingDelay = delay
                    pendingDisposal = packed >> 2 & 7
                    pendingTransparent = packed & 1 == 1 ? index : nil
                } else if label == 0xFF {
                    guard let size = byte(), size == 11 else { return nil }
                    let name = String(decoding: bytes[cursor..<cursor + 11], as: UTF8.self)
                    cursor += 11
                    guard let payload = subBlocks() else { return nil }
                    if name == "NETSCAPE2.0", payload.count == 3, payload[0] == 1 {
                        loopCount = Int(payload[1]) | Int(payload[2]) << 8
                    }
                } else if subBlocks() == nil {
                    return nil
                }
            case 0x2C:
                guard let left = word(), let top = word(), let w = word(), let h = word(),
                    let flags = byte()
                else { return nil }
                var entries = 0
                if flags & 0x80 != 0 {
                    entries = 1 << ((flags & 7) + 1)
                    cursor += 3 * entries
                }
                guard let minimum = byte(), let data = subBlocks() else { return nil }
                frames.append(
                    ParsedGIFFrame(
                        left: left, top: top, width: w, height: h, delay: pendingDelay,
                        disposal: pendingDisposal, transparentIndex: pendingTransparent,
                        localTableEntries: entries, minimumCodeSize: minimum, lzwBytes: data))
                pendingTransparent = nil
            default:
                return nil
            }
        }
    }
}

// MARK: ImageIO decoding

struct ImageIODecodedGIF {
    var frames: [PixelFrame]
    var delaysCentiseconds: [Int]
    var loopCount: Int?
}

func decodeWithImageIO(_ data: Data) -> ImageIODecodedGIF? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let count = CGImageSourceGetCount(source)
    let container = CGImageSourceCopyProperties(source, nil) as? [String: Any]
    let containerGIF = container?[kCGImagePropertyGIFDictionary as String] as? [String: Any]

    var frames = [PixelFrame]()
    var delays = [Int]()
    for index in 0..<count {
        guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let bitmapInfo =
            CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: bitmapInfo)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        frames.append(PixelFrame(width: width, height: height, bgra: bytes, timestamp: Double(index)))

        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
        let seconds = (gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double) ?? -1
        delays.append(Int((seconds * 100).rounded()))
    }
    return ImageIODecodedGIF(
        frames: frames, delaysCentiseconds: delays,
        loopCount: containerGIF?[kCGImagePropertyGIFLoopCount as String] as? Int)
}

// MARK: Synthetic scenes

/// Deterministic pseudo-random value for a coordinate, independent of frame order.
func hashNoise(_ x: Int, _ y: Int, seed: Int = 0) -> Int {
    var value = UInt64(truncatingIfNeeded: x &* 73_856_093 ^ y &* 19_349_663 ^ seed &* 83_492_791)
    value = (value ^ (value >> 13)) &* 0x5851_F42D_4C95_7F2D
    return Int((value >> 33) & 0x7FFF_FFFF)
}

struct SyntheticScene {
    enum Motion {
        /// Static background; two coloured rectangles move.
        case movingObjects
        /// The whole background gradient moves every frame.
        case scrollingBackground
    }

    var width: Int
    var height: Int
    var motion: Motion = .movingObjects
    /// Amplitude of the static per-pixel noise on the background (0 disables it).
    var noiseAmplitude = 3

    func frame(at index: Int) -> PixelFrame {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let shift = motion == .scrollingBackground ? index * 7 : 0
        let boxSize = max(width / 6, 4)
        let redBoxX = (index * 4) % max(width - boxSize, 1)
        let blueBoxY = (index * 3) % max(height - boxSize, 1)
        let textTop = height * 3 / 4
        let textLeft = width / 8
        let textWidth = width / 2
        let textHeight = max(height / 16, 6)

        for y in 0..<height {
            for x in 0..<width {
                var red = 20 + ((x + shift) % width) * 200 / width
                var green = 20 + y * 200 / height
                var blue = 140
                if noiseAmplitude > 0 {
                    let noise = hashNoise(x, y) % (2 * noiseAmplitude + 1) - noiseAmplitude
                    red += noise
                    green += noise
                    blue += noise
                }
                if x >= redBoxX && x < redBoxX + boxSize && y >= height / 5 && y < height / 5 + boxSize {
                    (red, green, blue) = (230, 40, 40)
                }
                if y >= blueBoxY && y < blueBoxY + boxSize && x >= width * 2 / 3
                    && x < width * 2 / 3 + boxSize
                {
                    (red, green, blue) = (40, 60, 230)
                }
                if x >= textLeft && x < textLeft + textWidth && y >= textTop && y < textTop + textHeight {
                    let ink = hashNoise(x / 2, y / 2, seed: 7) % 3 == 0
                    (red, green, blue) = ink ? (240, 240, 240) : (30, 30, 30)
                }
                let offset = (y * width + x) * 4
                bytes[offset] = UInt8(min(max(blue, 0), 255))
                bytes[offset + 1] = UInt8(min(max(green, 0), 255))
                bytes[offset + 2] = UInt8(min(max(red, 0), 255))
                bytes[offset + 3] = 255
            }
        }
        return PixelFrame(width: width, height: height, bgra: bytes, timestamp: Double(index) / 15)
    }

    func frames(count: Int) -> [PixelFrame] {
        (0..<count).map { frame(at: $0) }
    }
}

/// Encodes `frames` at a fixed delay and returns the GIF bytes.
func encode(_ frames: [PixelFrame], with encoder: GIFEncoding, delay: Int = 7) throws -> Data {
    for frame in frames { try encoder.append(frame, delayCentiseconds: delay) }
    return try encoder.finish()
}

func meanPSNR(_ reference: [PixelFrame], _ decoded: [PixelFrame]) -> Double {
    precondition(reference.count == decoded.count)
    let values = zip(reference, decoded).map { QualityMetrics.psnr($0, $1) }
    return values.reduce(0, +) / Double(values.count)
}

@Suite("GIF test support")
struct GIFTestSupportTests {
    @Test("Given the synthetic scene, when generated twice, then frames are identical")
    func sceneIsDeterministic() {
        let scene = SyntheticScene(width: 40, height: 30)
        #expect(scene.frame(at: 3) == scene.frame(at: 3))
        #expect(scene.frame(at: 3) != scene.frame(at: 4))
    }
}
