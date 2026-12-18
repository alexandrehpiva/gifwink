import Foundation

/// Writes a GIF89a stream in memory, one frame at a time.
///
/// Every frame carries its own colour table. From the second frame on, only the bounding box of the
/// pixels that changed (by more than `changeTolerance`) is written, and unchanged pixels inside the box
/// become a transparent index so the previous picture shows through (disposal method "do not dispose").
/// "Changed" is measured against the source colour that produced the pixel currently on screen, not
/// against the previous frame, so slow drifts below the tolerance cannot pile up unnoticed.
///
/// A frame that changes nothing is not written; its delay is added to the previous frame instead
/// (or, if that would overflow the 16-bit delay field, written as a 1x1 transparent frame).
public final class NativeGIFEncoder: GIFEncoding {
    public static let minimumDelayCentiseconds = 2
    public static let maximumDelayCentiseconds = Int(UInt16.max)
    public static let maximumDimension = Int(UInt16.max)

    private enum Marker {
        static let extensionIntroducer: UInt8 = 0x21
        static let imageSeparator: UInt8 = 0x2C
        static let trailer: UInt8 = 0x3B
        static let graphicControlLabel: UInt8 = 0xF9
        static let applicationLabel: UInt8 = 0xFF
        static let graphicControlBlockSize: UInt8 = 4
        static let applicationBlockSize: UInt8 = 11
        static let loopSubBlockSize: UInt8 = 3
        static let loopSubBlockID: UInt8 = 1
        static let blockTerminator: UInt8 = 0
    }

    private static let signature = Array("GIF89a".utf8)
    private static let loopApplication = Array("NETSCAPE2.0".utf8)
    /// Colour resolution field of the logical screen (7 means 8 bits per channel); no global table.
    private static let logicalScreenFlags: UInt8 = 0x70
    private static let doNotDisposeMethod: UInt8 = 1
    private static let transparencyFlag: UInt8 = 0x01
    private static let localTableFlag: UInt8 = 0x80
    private static let transparentIndex = 0
    private static let bytesPerPixel = 4

    private let options: EncodingOptions
    private var output = [UInt8]()
    private var width = 0
    private var height = 0
    /// Source colour behind each pixel currently shown, BGRA.
    private var reference = [UInt8]()
    private var frameCount = 0
    private var lastDelayOffset = 0
    private var lastDelay = 0
    private var finished = false

    public init(options: EncodingOptions) {
        self.options = options
    }

    public func append(_ frame: PixelFrame, delayCentiseconds: Int) throws {
        guard !finished else { throw GIFEncodingError.alreadyFinished }
        guard frame.width > 0, frame.height > 0 else { throw GIFEncodingError.emptyFrame }
        guard frame.width <= Self.maximumDimension, frame.height <= Self.maximumDimension else {
            throw GIFEncodingError.dimensionTooLarge(max(frame.width, frame.height))
        }
        let delay = min(
            max(delayCentiseconds, Self.minimumDelayCentiseconds), Self.maximumDelayCentiseconds)

        if frameCount == 0 {
            width = frame.width
            height = frame.height
            reference = frame.bgra
            writePreamble()
            let image = quantizer(transparent: false).quantize(
                bgra: frame.bgra, width: width, height: height)
            writeFrame(
                Region(left: 0, top: 0, width: width, height: height), image: image, transparent: false,
                delay: delay)
            return
        }

        guard frame.width == width, frame.height == height else {
            throw GIFEncodingError.frameSizeMismatch(
                expectedWidth: width, expectedHeight: height, actualWidth: frame.width,
                actualHeight: frame.height)
        }
        guard let region = changedRegion(frame) else {
            extendLastDelay(by: delay)
            return
        }

        var cropped = [UInt8](repeating: 0, count: region.width * region.height * Self.bytesPerPixel)
        var skip = [Bool](repeating: false, count: region.width * region.height)
        let unchanged = copyRegion(of: frame, region: region, into: &cropped, skip: &skip)
        let needsTransparency = unchanged > 0
        let image = quantizer(transparent: needsTransparency).quantize(
            bgra: cropped, width: region.width, height: region.height,
            skipping: needsTransparency ? skip : nil)
        writeFrame(region, image: image, transparent: needsTransparency, delay: delay)
    }

    public func finish() throws -> Data {
        guard !finished else { throw GIFEncodingError.alreadyFinished }
        guard frameCount > 0 else { throw GIFEncodingError.noFrames }
        finished = true
        output.append(Marker.trailer)
        return Data(output)
    }

    // MARK: Delta

    private struct Region {
        var left: Int
        var top: Int
        var width: Int
        var height: Int
    }

    @inline(__always)
    private func isChanged(
        _ new: UnsafeBufferPointer<UInt8>, _ old: UnsafeBufferPointer<UInt8>, at offset: Int, tolerance: Int
    ) -> Bool {
        abs(Int(new[offset]) - Int(old[offset])) > tolerance
            || abs(Int(new[offset + 1]) - Int(old[offset + 1])) > tolerance
            || abs(Int(new[offset + 2]) - Int(old[offset + 2])) > tolerance
    }

    private func changedRegion(_ frame: PixelFrame) -> Region? {
        let tolerance = options.changeTolerance
        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1
        frame.bgra.withUnsafeBufferPointer { new in
            reference.withUnsafeBufferPointer { old in
                for row in 0..<height {
                    let rowStart = row * width
                    var rowMin = -1
                    var rowMax = -1
                    for column in 0..<width
                    where isChanged(
                        new, old, at: (rowStart + column) * Self.bytesPerPixel, tolerance: tolerance)
                    {
                        if rowMin < 0 { rowMin = column }
                        rowMax = column
                    }
                    guard rowMin >= 0 else { continue }
                    minX = min(minX, rowMin)
                    maxX = max(maxX, rowMax)
                    minY = min(minY, row)
                    maxY = row
                }
            }
        }
        guard maxX >= 0 else { return nil }
        return Region(left: minX, top: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// Copies the region's source pixels, marks the unchanged ones in `skip`, and refreshes `reference`
    /// for the changed ones. Returns how many pixels in the region are unchanged.
    private func copyRegion(
        of frame: PixelFrame, region: Region, into cropped: inout [UInt8], skip: inout [Bool]
    ) -> Int {
        let tolerance = options.changeTolerance
        var unchanged = 0
        frame.bgra.withUnsafeBufferPointer { new in
            reference.withUnsafeMutableBufferPointer { old in
                cropped.withUnsafeMutableBufferPointer { cropped in
                    for row in 0..<region.height {
                        for column in 0..<region.width {
                            let source =
                                ((region.top + row) * width + region.left + column) * Self.bytesPerPixel
                            let target = (row * region.width + column) * Self.bytesPerPixel
                            for channel in 0..<Self.bytesPerPixel {
                                cropped[target + channel] = new[source + channel]
                            }
                            if isChanged(new, UnsafeBufferPointer(old), at: source, tolerance: tolerance) {
                                for channel in 0..<Self.bytesPerPixel {
                                    old[source + channel] = new[source + channel]
                                }
                            } else {
                                skip[row * region.width + column] = true
                                unchanged += 1
                            }
                        }
                    }
                }
            }
        }
        return unchanged
    }

    private func quantizer(transparent: Bool) -> MedianCutQuantizer {
        MedianCutQuantizer(
            maxColors: options.colorCount - (transparent ? 1 : 0), dither: options.dither,
            indexOffset: transparent ? 1 : 0)
    }

    // MARK: Stream writing

    private func appendLittleEndian(_ value: Int) {
        output.append(UInt8(truncatingIfNeeded: value))
        output.append(UInt8(truncatingIfNeeded: value >> 8))
    }

    private func writePreamble() {
        output.append(contentsOf: Self.signature)
        appendLittleEndian(width)
        appendLittleEndian(height)
        output.append(Self.logicalScreenFlags)
        output.append(0)  // background colour index
        output.append(0)  // pixel aspect ratio

        output.append(Marker.extensionIntroducer)
        output.append(Marker.applicationLabel)
        output.append(Marker.applicationBlockSize)
        output.append(contentsOf: Self.loopApplication)
        output.append(Marker.loopSubBlockSize)
        output.append(Marker.loopSubBlockID)
        appendLittleEndian(options.loopCount)
        output.append(Marker.blockTerminator)
    }

    private func writeFrame(_ region: Region, image: QuantizedImage, transparent: Bool, delay: Int) {
        var table = image.palette
        if transparent { table.insert(RGBColor(red: 0, green: 0, blue: 0), at: Self.transparentIndex) }
        let tableBits = max(1, Self.bitsNeeded(forEntryCount: table.count))
        let minimumCodeSize = max(LZWEncoder.minimumCodeSizeRange.lowerBound, tableBits)

        output.append(Marker.extensionIntroducer)
        output.append(Marker.graphicControlLabel)
        output.append(Marker.graphicControlBlockSize)
        output.append((Self.doNotDisposeMethod << 2) | (transparent ? Self.transparencyFlag : 0))
        lastDelayOffset = output.count
        lastDelay = delay
        appendLittleEndian(delay)
        output.append(UInt8(Self.transparentIndex))
        output.append(Marker.blockTerminator)

        output.append(Marker.imageSeparator)
        appendLittleEndian(region.left)
        appendLittleEndian(region.top)
        appendLittleEndian(region.width)
        appendLittleEndian(region.height)
        output.append(Self.localTableFlag | UInt8(tableBits - 1))
        for color in table {
            output.append(contentsOf: [color.red, color.green, color.blue])
        }
        for _ in table.count..<(1 << tableBits) {
            output.append(contentsOf: [0, 0, 0])
        }
        image.indices.withUnsafeBufferPointer { indices in
            output.append(contentsOf: LZWEncoder.imageData(indices, minimumCodeSize: minimumCodeSize))
        }
        frameCount += 1
    }

    private static func bitsNeeded(forEntryCount count: Int) -> Int {
        var bits = 0
        while 1 << bits < count { bits += 1 }
        return bits
    }

    private func extendLastDelay(by delay: Int) {
        let total = lastDelay + delay
        if total <= Self.maximumDelayCentiseconds {
            lastDelay = total
            output[lastDelayOffset] = UInt8(truncatingIfNeeded: total)
            output[lastDelayOffset + 1] = UInt8(truncatingIfNeeded: total >> 8)
            return
        }
        // Overflow of the 16-bit delay: show a 1x1 fully transparent frame for the extra time.
        let placeholder = QuantizedImage(palette: [], indices: [0])
        writeFrame(
            Region(left: 0, top: 0, width: 1, height: 1), image: placeholder, transparent: true, delay: delay)
    }
}
