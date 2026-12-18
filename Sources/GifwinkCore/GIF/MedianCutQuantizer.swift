import Foundation

public struct RGBColor: Sendable, Equatable, Hashable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

public struct QuantizedImage: Sendable, Equatable {
    public let palette: [RGBColor]
    /// One index per pixel. Palette entry `i` is addressed as `i + indexOffset`; skipped pixels hold 0.
    public let indices: [UInt8]
}

/// Reduces a BGRA region to a small palette (median cut over a 5-bit-per-channel histogram)
/// and maps pixels to it, optionally with Floyd-Steinberg error diffusion.
public struct MedianCutQuantizer: Sendable {
    public static let channelBits = 5
    private static let channelLevels = 1 << channelBits
    private static let binCount = 1 << (3 * channelBits)
    private static let statsPerBin = 4
    private static let unmappedBin: Int16 = -1

    public let maxColors: Int
    public let dither: DitherLevel
    /// Largest per-channel error that is not diffused to neighbouring pixels.
    private static let ditherNoiseFloor: Float = 6
    public let serpentine: Bool
    /// Palette entries start at this index. Use 1 to keep index 0 free for transparency.
    public let indexOffset: Int

    public init(maxColors: Int, dither: DitherLevel = .off, serpentine: Bool = true, indexOffset: Int = 0) {
        precondition(indexOffset >= 0 && indexOffset < 256, "index offset must be 0...255")
        self.maxColors = min(max(maxColors, 1), 256 - indexOffset)
        self.dither = dither
        self.serpentine = serpentine
        self.indexOffset = indexOffset
    }

    /// `skipping[p] == true` leaves pixel `p` out of the palette and the diffusion; it gets index 0.
    public func quantize(bgra: [UInt8], width: Int, height: Int, skipping: [Bool]? = nil) -> QuantizedImage {
        let pixelCount = width * height
        precondition(bgra.count == pixelCount * 4, "pixel buffer does not match dimensions")
        let skipMask = skipping ?? []
        precondition(skipping == nil || skipMask.count == pixelCount, "skip mask does not match dimensions")
        let hasMask = skipping != nil

        var stats = [Int](repeating: 0, count: Self.binCount * Self.statsPerBin)
        var order = [Int32]()
        var indices = [UInt8](repeating: 0, count: pixelCount)
        var palette = [RGBColor]()

        bgra.withUnsafeBufferPointer { source in
            skipMask.withUnsafeBufferPointer { skip in
                stats.withUnsafeMutableBufferPointer { stats in
                    order = Self.buildHistogram(source, skip: hasMask ? skip : nil, stats: stats)
                    palette = Self.medianCut(
                        order: &order, stats: UnsafeBufferPointer(stats), limit: maxColors)
                    indices.withUnsafeMutableBufferPointer { output in
                        mapPixels(
                            source, skip: hasMask ? skip : nil, stats: UnsafeBufferPointer(stats),
                            palette: palette, width: width, height: height, output: output)
                    }
                }
            }
        }
        return QuantizedImage(palette: palette, indices: indices)
    }

    // MARK: Histogram

    @inline(__always)
    private static func binIndex(red: Int, green: Int, blue: Int) -> Int {
        let shift = 8 - channelBits
        return (red >> shift) << (2 * channelBits) | (green >> shift) << channelBits | (blue >> shift)
    }

    private static func buildHistogram(
        _ source: UnsafeBufferPointer<UInt8>, skip: UnsafeBufferPointer<Bool>?,
        stats: UnsafeMutableBufferPointer<Int>
    ) -> [Int32] {
        let pixelCount = source.count / 4
        for pixel in 0..<pixelCount {
            if let skip, skip[pixel] { continue }
            let blue = Int(source[pixel * 4])
            let green = Int(source[pixel * 4 + 1])
            let red = Int(source[pixel * 4 + 2])
            let base = binIndex(red: red, green: green, blue: blue) * statsPerBin
            stats[base] += 1
            stats[base + 1] += red
            stats[base + 2] += green
            stats[base + 3] += blue
        }
        var occupied = [Int32]()
        for bin in 0..<binCount where stats[bin * statsPerBin] > 0 {
            occupied.append(Int32(bin))
        }
        return occupied
    }

    // MARK: Median cut

    private struct Box {
        var start: Int
        var end: Int
        var score: Double
        var channel: Int
    }

    @inline(__always)
    private static func channelValue(_ bin: Int32, channel: Int) -> Int {
        let mask = channelLevels - 1
        switch channel {
        case 0: return Int(bin) >> (2 * channelBits)
        case 1: return (Int(bin) >> channelBits) & mask
        default: return Int(bin) & mask
        }
    }

    /// Squared error of the box around its population-weighted mean (in bin units) and its widest channel.
    private static func analyze(
        _ order: UnsafeMutableBufferPointer<Int32>, start: Int, end: Int, stats: UnsafeBufferPointer<Int>
    ) -> (score: Double, channel: Int) {
        var total = 0.0
        var sums = [0.0, 0.0, 0.0]
        var squares = [0.0, 0.0, 0.0]
        var lows = [Int.max, Int.max, Int.max]
        var highs = [Int.min, Int.min, Int.min]
        for position in start..<end {
            let bin = order[position]
            let weight = Double(stats[Int(bin) * statsPerBin])
            total += weight
            for channel in 0..<3 {
                let value = channelValue(bin, channel: channel)
                sums[channel] += weight * Double(value)
                squares[channel] += weight * Double(value * value)
                lows[channel] = min(lows[channel], value)
                highs[channel] = max(highs[channel], value)
            }
        }
        var score = 0.0
        var widest = 0
        var widestRange = -1
        for channel in 0..<3 {
            score += squares[channel] - sums[channel] * sums[channel] / total
            let range = highs[channel] - lows[channel]
            if range > widestRange {
                widestRange = range
                widest = channel
            }
        }
        return (score, widest)
    }

    private static func medianCut(
        order: inout [Int32], stats: UnsafeBufferPointer<Int>, limit: Int
    ) -> [RGBColor] {
        guard !order.isEmpty else { return [] }
        var boxes = [Box]()
        order.withUnsafeMutableBufferPointer { order in
            let first = analyze(order, start: 0, end: order.count, stats: stats)
            boxes.append(Box(start: 0, end: order.count, score: first.score, channel: first.channel))

            while boxes.count < limit {
                var pick = -1
                var best = -1.0
                for (position, box) in boxes.enumerated() where box.end - box.start >= 2 && box.score > best {
                    best = box.score
                    pick = position
                }
                guard pick >= 0 else { break }

                let box = boxes[pick]
                let channel = box.channel
                var slice = UnsafeMutableBufferPointer(rebasing: order[box.start..<box.end])
                slice.sort { left, right in
                    let leftValue = channelValue(left, channel: channel)
                    let rightValue = channelValue(right, channel: channel)
                    return leftValue != rightValue ? leftValue < rightValue : left < right
                }

                var total = 0
                for position in box.start..<box.end { total += stats[Int(order[position]) * statsPerBin] }
                var running = 0
                var split = box.start + 1
                for position in box.start..<box.end - 1 {
                    running += stats[Int(order[position]) * statsPerBin]
                    split = position + 1
                    if running * 2 >= total { break }
                }

                let low = analyze(order, start: box.start, end: split, stats: stats)
                let high = analyze(order, start: split, end: box.end, stats: stats)
                boxes[pick] = Box(start: box.start, end: split, score: low.score, channel: low.channel)
                boxes.append(Box(start: split, end: box.end, score: high.score, channel: high.channel))
            }
        }

        return boxes.map { box in
            var count = 0
            var red = 0
            var green = 0
            var blue = 0
            for position in box.start..<box.end {
                let base = Int(order[position]) * statsPerBin
                count += stats[base]
                red += stats[base + 1]
                green += stats[base + 2]
                blue += stats[base + 3]
            }
            let half = count / 2
            return RGBColor(
                red: UInt8((red + half) / count), green: UInt8((green + half) / count),
                blue: UInt8((blue + half) / count))
        }
    }

    // MARK: Mapping and dithering

    private func mapPixels(
        _ source: UnsafeBufferPointer<UInt8>, skip: UnsafeBufferPointer<Bool>?,
        stats: UnsafeBufferPointer<Int>, palette: [RGBColor], width: Int, height: Int,
        output: UnsafeMutableBufferPointer<UInt8>
    ) {
        guard !palette.isEmpty else { return }
        let paletteRed = palette.map { Int($0.red) }
        let paletteGreen = palette.map { Int($0.green) }
        let paletteBlue = palette.map { Int($0.blue) }
        var cache = [Int16](repeating: Self.unmappedBin, count: Self.binCount)
        let offset = indexOffset
        let weight = Float(dither.errorWeight)

        /// Nearest palette entry by Euclidean RGB distance, remembered per 5-5-5 bin. A bin that held
        /// pixels of the region is resolved with its mean colour; a bin only reached through diffusion
        /// is resolved with the colour that landed in it.
        func lookup(bin: Int, red: Int, green: Int, blue: Int) -> Int {
            let cached = cache[bin]
            if cached != Self.unmappedBin { return Int(cached) }
            var targetRed = red
            var targetGreen = green
            var targetBlue = blue
            let count = stats[bin * Self.statsPerBin]
            if count > 0 {
                targetRed = stats[bin * Self.statsPerBin + 1] / count
                targetGreen = stats[bin * Self.statsPerBin + 2] / count
                targetBlue = stats[bin * Self.statsPerBin + 3] / count
            }
            var bestIndex = 0
            var bestDistance = Int.max
            for index in 0..<paletteRed.count {
                let deltaRed = paletteRed[index] - targetRed
                let deltaGreen = paletteGreen[index] - targetGreen
                let deltaBlue = paletteBlue[index] - targetBlue
                let distance = deltaRed * deltaRed + deltaGreen * deltaGreen + deltaBlue * deltaBlue
                if distance < bestDistance {
                    bestDistance = distance
                    bestIndex = index
                }
            }
            cache[bin] = Int16(bestIndex)
            return bestIndex
        }

        if weight == 0 {
            for pixel in 0..<width * height {
                if let skip, skip[pixel] { continue }
                let blue = Int(source[pixel * 4])
                let green = Int(source[pixel * 4 + 1])
                let red = Int(source[pixel * 4 + 2])
                let bin = Self.binIndex(red: red, green: green, blue: blue)
                output[pixel] = UInt8(lookup(bin: bin, red: red, green: green, blue: blue) + offset)
            }
            return
        }

        let channels = 3
        let rowLength = (width + 2) * channels
        var current = [Float](repeating: 0, count: rowLength)
        var next = [Float](repeating: 0, count: rowLength)
        for row in 0..<height {
            let forward = !serpentine || row % 2 == 0
            let direction = forward ? 1 : -1
            for step in 0..<width {
                let column = forward ? step : width - 1 - step
                let pixel = row * width + column
                if let skip, skip[pixel] { continue }
                let slot = (column + 1) * channels
                let blue = min(max(Float(source[pixel * 4]) + current[slot + 2], 0), 255)
                let green = min(max(Float(source[pixel * 4 + 1]) + current[slot + 1], 0), 255)
                let red = min(max(Float(source[pixel * 4 + 2]) + current[slot], 0), 255)
                let redInt = Int(red + 0.5)
                let greenInt = Int(green + 0.5)
                let blueInt = Int(blue + 0.5)
                let bin = Self.binIndex(red: redInt, green: greenInt, blue: blueInt)
                let index = lookup(bin: bin, red: redInt, green: greenInt, blue: blueInt)
                output[pixel] = UInt8(index + offset)

                let rawRed = red - Float(paletteRed[index])
                let rawGreen = green - Float(paletteGreen[index])
                let rawBlue = blue - Float(paletteBlue[index])
                // Near-exact matches (flat interface colours) are left alone; diffusing a tiny error
                // would sprinkle noise over areas that are already correct.
                if max(abs(rawRed), abs(rawGreen), abs(rawBlue)) < Self.ditherNoiseFloor { continue }
                let errorRed = rawRed * weight
                let errorGreen = rawGreen * weight
                let errorBlue = rawBlue * weight
                let ahead = slot + direction * channels
                let behind = slot - direction * channels
                current[ahead] += errorRed * (7.0 / 16.0)
                current[ahead + 1] += errorGreen * (7.0 / 16.0)
                current[ahead + 2] += errorBlue * (7.0 / 16.0)
                next[behind] += errorRed * (3.0 / 16.0)
                next[behind + 1] += errorGreen * (3.0 / 16.0)
                next[behind + 2] += errorBlue * (3.0 / 16.0)
                next[slot] += errorRed * (5.0 / 16.0)
                next[slot + 1] += errorGreen * (5.0 / 16.0)
                next[slot + 2] += errorBlue * (5.0 / 16.0)
                next[ahead] += errorRed * (1.0 / 16.0)
                next[ahead + 1] += errorGreen * (1.0 / 16.0)
                next[ahead + 2] += errorBlue * (1.0 / 16.0)
            }
            swap(&current, &next)
            for position in 0..<rowLength { next[position] = 0 }
        }
    }
}
