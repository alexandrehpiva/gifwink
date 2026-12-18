import Testing

@testable import GifwinkCore

@Suite("Median cut quantizer")
struct GIFQuantizerTests {
    private func bgra(_ colors: [RGBColor]) -> [UInt8] {
        colors.flatMap { [$0.blue, $0.green, $0.red, 255] }
    }

    private func rebuild(_ image: QuantizedImage, offset: Int = 0) -> [RGBColor] {
        image.indices.map { image.palette[Int($0) - offset] }
    }

    /// Colours whose 5-bit bins are all different, so they can be told apart after histogramming.
    private func distinctColors(_ count: Int) -> [RGBColor] {
        var colors = [RGBColor]()
        for index in 0..<count {
            let red: Int = (index * 40 + 8) % 256
            let green: Int = (index * 72 + 16) % 256
            let blue: Int = (index * 24 + 32) % 256
            colors.append(RGBColor(red: UInt8(red), green: UInt8(green), blue: UInt8(blue)))
        }
        return colors
    }

    @Test("Given an image with K <= N exact colours, when quantized, then every pixel is reproduced exactly")
    func exactColoursAreKept() {
        let palette = distinctColors(12)
        let pixels = (0..<600).map { palette[($0 * 7 + $0 / 5) % palette.count] }
        let image = MedianCutQuantizer(maxColors: 16).quantize(bgra: bgra(pixels), width: 30, height: 20)
        #expect(rebuild(image) == pixels)
        #expect(image.palette.count == Set(pixels).count)
    }

    @Test("Given K exactly equal to N, when quantized, then nothing is lost")
    func exactlyAsManyColoursAsEntries() {
        let palette = distinctColors(16)
        let pixels = (0..<256).map { palette[$0 % 16] }
        let image = MedianCutQuantizer(maxColors: 16).quantize(bgra: bgra(pixels), width: 16, height: 16)
        #expect(rebuild(image) == pixels)
    }

    @Test("Given a smooth gradient, when quantized to 16 and 256 colours, then the palette never exceeds N")
    func gradientRespectsLimit() {
        let pixels = (0..<(64 * 64)).map { index -> RGBColor in
            let x = index % 64
            let y = index / 64
            return RGBColor(red: UInt8(x * 4), green: UInt8(y * 4), blue: UInt8((x + y) * 2))
        }
        for limit in [16, 256] {
            for dither in DitherLevel.allCases {
                let image = MedianCutQuantizer(maxColors: limit, dither: dither)
                    .quantize(bgra: bgra(pixels), width: 64, height: 64)
                #expect(image.palette.count <= limit)
                #expect(image.palette.count > limit / 2, "palette should use most of the budget")
                #expect(image.indices.allSatisfy { Int($0) < image.palette.count })
            }
        }
    }

    @Test("Given more colours, when the budget grows from 16 to 256, then the error shrinks")
    func moreColoursMeansLessError() {
        var pixels = [RGBColor]()
        for index in 0..<(64 * 64) {
            let red: Int = index % 64 * 4
            let green: Int = index / 64 * 4
            let blue: Int = index * 3 % 256
            pixels.append(RGBColor(red: UInt8(red), green: UInt8(green), blue: UInt8(blue)))
        }
        let source = PixelFrame(width: 64, height: 64, bgra: bgra(pixels), timestamp: 0)
        func psnr(_ limit: Int) -> Double {
            let image = MedianCutQuantizer(maxColors: limit).quantize(
                bgra: source.bgra, width: 64, height: 64)
            return QualityMetrics.psnr(
                source, PixelFrame(width: 64, height: 64, bgra: bgra(rebuild(image)), timestamp: 0))
        }
        #expect(psnr(256) > psnr(16) + 3)
    }

    @Test("Given a palette entry, when two colours share a bin, then the entry is their true mean")
    func paletteEntryIsTrueMean() {
        // Both colours fall into the same 5-bit bin (values 96...103).
        let pixels = [RGBColor(red: 96, green: 96, blue: 96), RGBColor(red: 103, green: 99, blue: 98)]
        let image = MedianCutQuantizer(maxColors: 16).quantize(bgra: bgra(pixels), width: 2, height: 1)
        #expect(image.palette == [RGBColor(red: 100, green: 98, blue: 97)])
    }

    @Test(
        "Given skipped pixels and an index offset, when quantized, then they get index 0 and others start at 1"
    )
    func skippedPixelsAndOffset() {
        let palette = distinctColors(3)
        let pixels = [palette[0], palette[1], palette[2], palette[0]]
        let image = MedianCutQuantizer(maxColors: 16, indexOffset: 1).quantize(
            bgra: bgra(pixels), width: 4, height: 1, skipping: [false, true, false, false])
        #expect(image.indices[1] == 0)
        #expect(image.indices.enumerated().filter { $0.offset != 1 }.allSatisfy { $0.element >= 1 })
        #expect(image.palette.count == 2, "skipped colours stay out of the palette")
        #expect(image.palette[Int(image.indices[0]) - 1] == pixels[0])
        #expect(image.palette[Int(image.indices[2]) - 1] == pixels[2])
        #expect(image.indices[0] == image.indices[3])
    }

    @Test("Given a gradient, when dithered, then it differs from plain mapping but stays within the palette")
    func ditheringChangesMapping() {
        let pixels = (0..<(64 * 16)).map { index -> RGBColor in
            let value = UInt8(index % 64 * 4)
            return RGBColor(red: value, green: value, blue: value)
        }
        let plain = MedianCutQuantizer(maxColors: 16, dither: .off).quantize(
            bgra: bgra(pixels), width: 64, height: 16)
        let dithered = MedianCutQuantizer(maxColors: 16, dither: .strong).quantize(
            bgra: bgra(pixels), width: 64, height: 16)
        #expect(plain.indices != dithered.indices)
        #expect(dithered.indices.allSatisfy { Int($0) < dithered.palette.count })
    }

    @Test("Given dithering on, when quantized twice, then the output is deterministic")
    func ditheringIsDeterministic() {
        var pixels = [RGBColor]()
        for index in 0..<(32 * 32) {
            let red: Int = index % 32 * 8
            let blue: Int = index / 32 * 8
            pixels.append(RGBColor(red: UInt8(red), green: 90, blue: UInt8(blue)))
        }
        let quantizer = MedianCutQuantizer(maxColors: 16, dither: .light)
        #expect(
            quantizer.quantize(bgra: bgra(pixels), width: 32, height: 32)
                == quantizer.quantize(bgra: bgra(pixels), width: 32, height: 32))
    }
}
