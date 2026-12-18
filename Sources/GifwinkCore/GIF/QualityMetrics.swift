import Foundation

/// Objective similarity between two frames of equal size. Alpha is ignored.
public enum QualityMetrics {
    public static let ssimBlockSize = 8

    private static let peak = 255.0
    private static let stabilityLuma = (0.01 * peak) * (0.01 * peak)
    private static let stabilityContrast = (0.03 * peak) * (0.03 * peak)

    /// Peak signal-to-noise ratio over the colour channels, in dB. Identical frames give `.infinity`.
    public static func psnr(_ reference: PixelFrame, _ candidate: PixelFrame) -> Double {
        precondition(
            reference.width == candidate.width && reference.height == candidate.height,
            "frames must have the same size")
        var squaredError = 0.0
        var samples = 0.0
        reference.bgra.withUnsafeBufferPointer { left in
            candidate.bgra.withUnsafeBufferPointer { right in
                var accumulator = 0
                for pixel in 0..<reference.width * reference.height {
                    for channel in 0..<3 {
                        let delta = Int(left[pixel * 4 + channel]) - Int(right[pixel * 4 + channel])
                        accumulator += delta * delta
                    }
                }
                squaredError = Double(accumulator)
                samples = Double(reference.width * reference.height * 3)
            }
        }
        guard squaredError > 0 else { return .infinity }
        return 10 * log10(peak * peak / (squaredError / samples))
    }

    /// Mean structural similarity over 8x8 luma blocks (edge blocks are clipped). 1 means identical.
    public static func ssim(_ reference: PixelFrame, _ candidate: PixelFrame) -> Double {
        precondition(
            reference.width == candidate.width && reference.height == candidate.height,
            "frames must have the same size")
        let left = luma(reference)
        let right = luma(candidate)
        let width = reference.width
        let height = reference.height
        var total = 0.0
        var blocks = 0.0
        for blockTop in stride(from: 0, to: height, by: ssimBlockSize) {
            for blockLeft in stride(from: 0, to: width, by: ssimBlockSize) {
                let blockBottom = min(blockTop + ssimBlockSize, height)
                let blockRight = min(blockLeft + ssimBlockSize, width)
                let count = Double((blockBottom - blockTop) * (blockRight - blockLeft))
                var sumLeft = 0.0
                var sumRight = 0.0
                var squareLeft = 0.0
                var squareRight = 0.0
                var cross = 0.0
                for row in blockTop..<blockBottom {
                    for column in blockLeft..<blockRight {
                        let a = left[row * width + column]
                        let b = right[row * width + column]
                        sumLeft += a
                        sumRight += b
                        squareLeft += a * a
                        squareRight += b * b
                        cross += a * b
                    }
                }
                let meanLeft = sumLeft / count
                let meanRight = sumRight / count
                let varianceLeft = squareLeft / count - meanLeft * meanLeft
                let varianceRight = squareRight / count - meanRight * meanRight
                let covariance = cross / count - meanLeft * meanRight
                let numerator =
                    (2 * meanLeft * meanRight + stabilityLuma) * (2 * covariance + stabilityContrast)
                let denominator =
                    (meanLeft * meanLeft + meanRight * meanRight + stabilityLuma)
                    * (varianceLeft + varianceRight + stabilityContrast)
                total += numerator / denominator
                blocks += 1
            }
        }
        return total / blocks
    }

    private static func luma(_ frame: PixelFrame) -> [Double] {
        var result = [Double](repeating: 0, count: frame.width * frame.height)
        for pixel in 0..<result.count {
            let blue = Double(frame.bgra[pixel * 4])
            let green = Double(frame.bgra[pixel * 4 + 1])
            let red = Double(frame.bgra[pixel * 4 + 2])
            result[pixel] = 0.299 * red + 0.587 * green + 0.114 * blue
        }
        return result
    }
}
