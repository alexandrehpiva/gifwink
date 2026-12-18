import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Baseline encoder on top of the system GIF writer. It cannot tune palette size, dithering or
/// frame deltas, so it serves as a comparison point and as a fallback.
public final class ImageIOGIFEncoder: GIFEncoding {
    private let loopCount: Int
    private var frames = [(image: CGImage, delayCentiseconds: Int)]()
    private var width = 0
    private var height = 0

    public init(loopCount: Int = 0) {
        self.loopCount = max(loopCount, 0)
    }

    public func append(_ frame: PixelFrame, delayCentiseconds: Int) throws {
        guard frame.width > 0, frame.height > 0 else { throw GIFEncodingError.emptyFrame }
        if frames.isEmpty {
            width = frame.width
            height = frame.height
        } else if frame.width != width || frame.height != height {
            throw GIFEncodingError.frameSizeMismatch(
                expectedWidth: width, expectedHeight: height, actualWidth: frame.width,
                actualHeight: frame.height)
        }
        guard let provider = CGDataProvider(data: Data(frame.bgra) as CFData) else {
            throw GIFEncodingError.imageDestinationFailed
        }
        let bitmapInfo = CGBitmapInfo(
            rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard
            let image = CGImage(
                width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: frame.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: bitmapInfo, provider: provider, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent)
        else { throw GIFEncodingError.imageDestinationFailed }
        frames.append((image, delayCentiseconds))
    }

    public func finish() throws -> Data {
        guard !frames.isEmpty else { throw GIFEncodingError.noFrames }
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.gif.identifier as CFString, frames.count, nil)
        else { throw GIFEncodingError.imageDestinationFailed }

        let fileProperties =
            [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: loopCount]]
        CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)
        for frame in frames {
            let frameProperties = [
                kCGImagePropertyGIFDictionary as String: [
                    kCGImagePropertyGIFDelayTime as String: Double(frame.delayCentiseconds) / 100
                ]
            ]
            CGImageDestinationAddImage(destination, frame.image, frameProperties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw GIFEncodingError.imageDestinationFailed }
        frames.removeAll()
        return data as Data
    }
}
