import Foundation
import Testing

@testable import GifwinkCore

@Suite("Native GIF encoder")
struct GIFEncoderTests {
    private let options = EncodingOptions(
        colorCount: 256, dither: .light, scalePercent: 100, changeTolerance: 0)

    private func encodeNative(
        _ frames: [PixelFrame], options: EncodingOptions? = nil, delay: Int = 7
    ) throws -> Data {
        try encode(frames, with: NativeGIFEncoder(options: options ?? self.options), delay: delay)
    }

    @Test("Given a scene, when encoded, then ImageIO reads frame count, size, infinite loop and delays")
    func roundTripStructure() throws {
        let scene = SyntheticScene(width: 160, height: 100)
        let frames = scene.frames(count: 10)
        let data = try encodeNative(frames, delay: 7)
        let bytes = [UInt8](data)

        #expect(Array(bytes.prefix(6)) == Array("GIF89a".utf8))
        #expect(bytes.last == 0x3B)
        let decoded = try #require(decodeWithImageIO(data))
        #expect(decoded.frames.count == 10)
        #expect(decoded.frames.allSatisfy { $0.width == 160 && $0.height == 100 })
        #expect(decoded.loopCount == 0)
        #expect(decoded.delaysCentiseconds == Array(repeating: 7, count: 10))
    }

    @Test(
        "Given a scene at 256 colours, when decoded by ImageIO, then every frame matches the source closely")
    func roundTripFidelity() throws {
        let scene = SyntheticScene(width: 160, height: 100)
        let frames = scene.frames(count: 10)
        let decoded = try #require(decodeWithImageIO(try encodeNative(frames)))
        let psnr = meanPSNR(frames, decoded.frames)
        print("roundtrip mean PSNR (256 colours, light dither): \(psnr)")
        #expect(psnr > 32)
    }

    @Test("Given my own GIF parser, when reading the output, then the structure follows GIF89a")
    func structureIsWellFormed() throws {
        let frames = SyntheticScene(width: 120, height: 80).frames(count: 6)
        let gif = try #require(ParsedGIF([UInt8](try encodeNative(frames))))
        #expect(gif.signature == "GIF89a")
        #expect(gif.width == 120 && gif.height == 80)
        #expect(!gif.hasGlobalTable)
        #expect(gif.loopCount == 0)
        #expect(gif.endsWithTrailer)
        #expect(gif.frames.count == 6)
        for frame in gif.frames {
            #expect(frame.disposal == 1)
            #expect(frame.localTableEntries >= 2 && frame.localTableEntries.nonzeroBitCount == 1)
            let decoded = ReferenceLZW.decode(frame.lzwBytes, minimumCodeSize: frame.minimumCodeSize)
            #expect(decoded?.count == frame.width * frame.height)
            #expect(decoded?.allSatisfy { Int($0) < frame.localTableEntries } == true)
        }
    }

    @Test("Given a custom loop count, when encoded, then the NETSCAPE extension carries it")
    func loopCountIsWritten() throws {
        let custom = EncodingOptions(
            colorCount: 64, dither: .off, scalePercent: 100, changeTolerance: 0, loopCount: 3)
        let frames = SyntheticScene(width: 40, height: 30).frames(count: 2)
        let gif = try #require(ParsedGIF([UInt8](try encodeNative(frames, options: custom))))
        #expect(gif.loopCount == 3)
    }

    @Test("Given delays below the minimum, when appended, then they are raised to 2 centiseconds")
    func delayIsClamped() throws {
        let encoder = NativeGIFEncoder(options: options)
        let frames = SyntheticScene(width: 40, height: 30).frames(count: 2)
        try encoder.append(frames[0], delayCentiseconds: 0)
        try encoder.append(frames[1], delayCentiseconds: -5)
        let gif = try #require(ParsedGIF([UInt8](try encoder.finish())))
        #expect(gif.frames.map(\.delay) == [2, 2])
    }

    @Test("Given only a small rectangle changes, when encoded, then later frames cover just that rectangle")
    func deltaUsesBoundingBox() throws {
        let scene = SyntheticScene(width: 200, height: 120, noiseAmplitude: 0)
        var frames = [scene.frame(at: 0)]
        var bytes = frames[0].bgra
        for index in 1..<5 {
            // A checkerboard patch of 10x6 moves along the diagonal; everything else stays identical.
            let left = 20 + index * 15
            let top = 30 + index * 5
            for y in top..<top + 6 {
                for x in left..<left + 10 where (x - left + y - top) % 2 == 0 {
                    let offset = (y * 200 + x) * 4
                    (bytes[offset], bytes[offset + 1], bytes[offset + 2]) = (10, 220, 30)
                }
            }
            frames.append(PixelFrame(width: 200, height: 120, bgra: bytes, timestamp: Double(index)))
        }
        let gif = try #require(ParsedGIF([UInt8](try encodeNative(frames))))
        #expect(gif.frames.count == 5)
        #expect(gif.frames[0].width == 200 && gif.frames[0].height == 120)
        #expect(gif.frames[0].transparentIndex == nil)
        for (index, frame) in gif.frames.enumerated().dropFirst() {
            // Each frame adds a patch that overlaps nothing before it, so the box is exactly the patch.
            #expect(frame.left == 20 + index * 15 && frame.top == 30 + index * 5)
            #expect(frame.width == 10 && frame.height == 6)
            #expect(frame.transparentIndex == 0)
        }
        let decoded = try #require(decodeWithImageIO(try encodeNative(frames)))
        #expect(meanPSNR(frames, decoded.frames) > 35)
    }

    @Test(
        "Given a sparse change and a full change sequence, when encoded, then the sparse GIF is far smaller")
    func deltaShrinksOutput() throws {
        let sparse = SyntheticScene(width: 240, height: 150, motion: .movingObjects).frames(count: 20)
        let dense = SyntheticScene(width: 240, height: 150, motion: .scrollingBackground).frames(count: 20)
        let sparseData = try encodeNative(sparse)
        let denseData = try encodeNative(dense)
        print("delta sizes: sparse=\(sparseData.count) bytes, dense=\(denseData.count) bytes")
        #expect(sparseData.count * 3 < denseData.count)

        let decoded = try #require(decodeWithImageIO(sparseData))
        #expect(meanPSNR(sparse, decoded.frames) > 32)
    }

    @Test("Given identical consecutive frames, when encoded, then no frame is written and delays add up")
    func identicalFramesMergeDelay() throws {
        let scene = SyntheticScene(width: 80, height: 60)
        let first = scene.frame(at: 0)
        let encoder = NativeGIFEncoder(options: options)
        try encoder.append(first, delayCentiseconds: 5)
        try encoder.append(first, delayCentiseconds: 6)
        try encoder.append(first, delayCentiseconds: 1)
        try encoder.append(scene.frame(at: 6), delayCentiseconds: 4)
        let gif = try #require(ParsedGIF([UInt8](try encoder.finish())))
        #expect(gif.frames.count == 2)
        #expect(gif.frames.map(\.delay) == [5 + 6 + 2, 4])
    }

    @Test(
        "Given merged delays that overflow 16 bits, when encoded, then a 1x1 transparent frame carries the rest"
    )
    func delayOverflowUsesPlaceholderFrame() throws {
        let first = SyntheticScene(width: 20, height: 20).frame(at: 0)
        let encoder = NativeGIFEncoder(options: options)
        try encoder.append(first, delayCentiseconds: 60_000)
        try encoder.append(first, delayCentiseconds: 10_000)
        let gif = try #require(ParsedGIF([UInt8](try encoder.finish())))
        #expect(gif.frames.count == 2)
        #expect(gif.frames[1].width == 1 && gif.frames[1].height == 1)
        #expect(gif.frames[1].transparentIndex == 0)
        #expect(gif.frames.map(\.delay) == [60_000, 10_000])
    }

    @Test("Given slow drift below the tolerance, when encoded, then error never exceeds the tolerance")
    func driftDoesNotAccumulate() throws {
        let tolerance = 3
        let tolerant = EncodingOptions(
            colorCount: 64, dither: .off, scalePercent: 100, changeTolerance: tolerance)
        // Colours sit at the start of their 5-bit bin so a drift of up to 7 keeps the bin (and the mean) exact.
        var frames = [PixelFrame]()
        for step in 0..<10 {
            var bytes = [UInt8](repeating: 255, count: 16 * 16 * 4)
            for y in 0..<16 {
                for x in 0..<16 {
                    let base = x < 8 ? 64 : 128
                    let value = UInt8(base + step % 8)
                    let offset = (y * 16 + x) * 4
                    (bytes[offset], bytes[offset + 1], bytes[offset + 2]) = (value, value, value)
                }
            }
            frames.append(PixelFrame(width: 16, height: 16, bgra: bytes, timestamp: Double(step)))
        }
        let decoded = try #require(decodeWithImageIO(try encodeNative(frames, options: tolerant)))
        // Identical frames are merged, so compare each source frame with the picture on screen at its time.
        var shownIndex = 0
        var elapsed = 0
        let frameDelay = 7
        let delays = decoded.delaysCentiseconds
        for (index, source) in frames.enumerated() {
            while shownIndex + 1 < delays.count && elapsed >= delays[shownIndex] {
                elapsed -= delays[shownIndex]
                shownIndex += 1
            }
            let shown = decoded.frames[shownIndex]
            let worst =
                zip(source.bgra, shown.bgra).enumerated()
                .filter { $0.offset % 4 != 3 }
                .map { abs(Int($0.element.0) - Int($0.element.1)) }
                .max() ?? 0
            #expect(worst <= tolerance, "frame \(index) is off by \(worst)")
            elapsed += frameDelay
        }
    }

    @Test("Given a frame of another size, when appended, then a typed error is thrown")
    func mismatchedSizeThrows() throws {
        let encoder = NativeGIFEncoder(options: options)
        try encoder.append(SyntheticScene(width: 30, height: 20).frame(at: 0), delayCentiseconds: 5)
        let other = SyntheticScene(width: 31, height: 20).frame(at: 0)
        #expect(
            throws: GIFEncodingError.frameSizeMismatch(
                expectedWidth: 30, expectedHeight: 20, actualWidth: 31, actualHeight: 20)
        ) {
            try encoder.append(other, delayCentiseconds: 5)
        }
    }

    @Test("Given no frames, when finished, then a typed error is thrown")
    func finishWithoutFramesThrows() {
        let encoder = NativeGIFEncoder(options: options)
        #expect(throws: GIFEncodingError.noFrames) { try encoder.finish() }
    }

    @Test("Given a finished encoder, when appending again, then a typed error is thrown")
    func appendAfterFinishThrows() throws {
        let encoder = NativeGIFEncoder(options: options)
        try encoder.append(SyntheticScene(width: 30, height: 20).frame(at: 0), delayCentiseconds: 5)
        _ = try encoder.finish()
        #expect(throws: GIFEncodingError.alreadyFinished) {
            try encoder.append(SyntheticScene(width: 30, height: 20).frame(at: 1), delayCentiseconds: 5)
        }
    }

    @Test("Given a 1x1 pixel frame, when encoded, then ImageIO still reads it")
    func onePixelFrame() throws {
        let frame = PixelFrame(width: 1, height: 1, bgra: [10, 20, 30, 255], timestamp: 0)
        let decoded = try #require(decodeWithImageIO(try encodeNative([frame])))
        #expect(decoded.frames.count == 1)
        #expect(Array(decoded.frames[0].bgra.prefix(3)) == [10, 20, 30])
    }

    @Test("Given an 800x500 frame, when encoded, then the time per frame is reported")
    func frameTiming() throws {
        let scene = SyntheticScene(width: 800, height: 500, motion: .scrollingBackground)
        let frames = scene.frames(count: 6)
        let balanced = QualityPreset.balanced.options
        let encoder = NativeGIFEncoder(options: balanced)
        try encoder.append(frames[0], delayCentiseconds: 7)
        let start = ContinuousClock.now
        for frame in frames.dropFirst() { try encoder.append(frame, delayCentiseconds: 7) }
        let elapsed = ContinuousClock.now - start
        let milliseconds =
            Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
        let perFrame = milliseconds / Double(frames.count - 1)
        print("800x500 full-change frame: \(perFrame) ms per frame (balanced preset)")
        #if !DEBUG
            #expect(perFrame < 60)
        #endif
    }
}
