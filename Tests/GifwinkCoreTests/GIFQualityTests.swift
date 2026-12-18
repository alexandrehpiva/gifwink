import Foundation
import Testing

@testable import GifwinkCore

@Suite("GIF quality and presets")
struct GIFQualityTests {
    private let fullScene = SyntheticScene(width: 320, height: 200)
    /// The capture applies `scalePercent` before encoding, so the small preset sees a 75% sequence.
    private let scaledScene = SyntheticScene(width: 240, height: 150)
    private let frameCount = 16

    private struct Measurement {
        var bytes: Int
        var psnr: Double
        var ssim: Double
    }

    private func measure(_ frames: [PixelFrame], encoder: GIFEncoding) throws -> Measurement {
        let data = try encode(frames, with: encoder)
        let decoded = try #require(decodeWithImageIO(data))
        #expect(decoded.frames.count > 0)
        let ssim =
            zip(frames, decoded.frames).map { QualityMetrics.ssim($0, $1) }.reduce(0, +)
            / Double(frames.count)
        return Measurement(bytes: data.count, psnr: meanPSNR(frames, decoded.frames), ssim: ssim)
    }

    @Test("Given the three presets, when the same scene is encoded, then size grows small < balanced < best")
    func presetsOrderBySize() throws {
        let fullFrames = fullScene.frames(count: frameCount)
        let scaledFrames = scaledScene.frames(count: frameCount)
        let small = try measure(
            scaledFrames, encoder: NativeGIFEncoder(options: QualityPreset.small.options))
        let balanced = try measure(
            fullFrames, encoder: NativeGIFEncoder(options: QualityPreset.balanced.options))
        let best = try measure(fullFrames, encoder: NativeGIFEncoder(options: QualityPreset.best.options))

        print("preset | scene | bytes | PSNR dB | SSIM")
        print("small | 240x150 (75%) | \(small.bytes) | \(fmt(small.psnr)) | \(fmt(small.ssim))")
        print("balanced | 320x200 | \(balanced.bytes) | \(fmt(balanced.psnr)) | \(fmt(balanced.ssim))")
        print("best | 320x200 | \(best.bytes) | \(fmt(best.psnr)) | \(fmt(best.ssim))")

        #expect(small.bytes < balanced.bytes)
        #expect(balanced.bytes < best.bytes)
        #expect(best.psnr >= balanced.psnr)
    }

    @Test("Given the same scene and size, when best and balanced are compared, then best is not worse")
    func bestIsNotWorseThanBalanced() throws {
        let frames = fullScene.frames(count: frameCount)
        let balanced = try measure(frames, encoder: NativeGIFEncoder(options: QualityPreset.balanced.options))
        let best = try measure(frames, encoder: NativeGIFEncoder(options: QualityPreset.best.options))
        #expect(best.psnr >= balanced.psnr)
        #expect(best.ssim >= balanced.ssim - 0.001)
    }

    @Test(
        "Given the same scene, when native and ImageIO encoders run, then both give valid GIFs (table printed)"
    )
    func compareWithImageIO() throws {
        let frames = fullScene.frames(count: frameCount)
        let native = try measure(frames, encoder: NativeGIFEncoder(options: QualityPreset.balanced.options))
        let nativeBest = try measure(frames, encoder: NativeGIFEncoder(options: QualityPreset.best.options))
        let system = try measure(frames, encoder: ImageIOGIFEncoder())

        print("encoder | bytes | PSNR dB | SSIM")
        print("native balanced | \(native.bytes) | \(fmt(native.psnr)) | \(fmt(native.ssim))")
        print("native best | \(nativeBest.bytes) | \(fmt(nativeBest.psnr)) | \(fmt(nativeBest.ssim))")
        print("ImageIO | \(system.bytes) | \(fmt(system.psnr)) | \(fmt(system.ssim))")

        #expect(native.psnr > 30)
        #expect(system.bytes > 0)
    }

    @Test("Given ImageIO output, when read back, then loop count and delays are as requested")
    func imageIOEncoderIsValid() throws {
        let frames = fullScene.frames(count: 4)
        let data = try encode(frames, with: ImageIOGIFEncoder(loopCount: 0), delay: 9)
        #expect(Array(data.prefix(4)) == Array("GIF8".utf8))
        let decoded = try #require(decodeWithImageIO(data))
        #expect(decoded.frames.count == 4)
        #expect(decoded.delaysCentiseconds == [9, 9, 9, 9])
        #expect(decoded.loopCount == 0)
    }

    @Test("Given no frames or mismatched frames, when ImageIO encodes, then typed errors are thrown")
    func imageIOEncoderErrors() throws {
        #expect(throws: GIFEncodingError.noFrames) { try ImageIOGIFEncoder().finish() }
        let encoder = ImageIOGIFEncoder()
        try encoder.append(SyntheticScene(width: 10, height: 10).frame(at: 0), delayCentiseconds: 5)
        #expect(throws: GIFEncodingError.self) {
            try encoder.append(SyntheticScene(width: 11, height: 10).frame(at: 0), delayCentiseconds: 5)
        }
    }

    @Test("Given identical frames, when compared, then PSNR is infinite and SSIM is 1")
    func metricsForIdenticalFrames() {
        let frame = fullScene.frame(at: 0)
        #expect(QualityMetrics.psnr(frame, frame) == .infinity)
        #expect(abs(QualityMetrics.ssim(frame, frame) - 1) < 1e-9)
    }

    @Test("Given a known uniform error, when PSNR is computed, then it matches the formula")
    func psnrMatchesFormula() {
        let black = PixelFrame(width: 4, height: 4, bgra: [UInt8](repeating: 0, count: 64), timestamp: 0)
        var offBytes = [UInt8](repeating: 0, count: 64)
        for pixel in 0..<16 {
            (offBytes[pixel * 4], offBytes[pixel * 4 + 1], offBytes[pixel * 4 + 2]) = (10, 10, 10)
        }
        let off = PixelFrame(width: 4, height: 4, bgra: offBytes, timestamp: 0)
        let expected = 10 * log10(255.0 * 255.0 / 100.0)
        #expect(abs(QualityMetrics.psnr(black, off) - expected) < 1e-9)
    }

    @Test("Given increasing noise, when SSIM is computed, then it decreases")
    func ssimDropsWithNoise() {
        let reference = fullScene.frame(at: 0)
        func noisy(_ amplitude: Int) -> PixelFrame {
            var bytes = reference.bgra
            for pixel in 0..<(reference.width * reference.height) {
                let noise = hashNoise(pixel, 1, seed: 3) % (2 * amplitude + 1) - amplitude
                for channel in 0..<3 {
                    let value: Int = Int(bytes[pixel * 4 + channel]) + noise
                    bytes[pixel * 4 + channel] = UInt8(min(max(value, 0), 255))
                }
            }
            return PixelFrame(width: reference.width, height: reference.height, bgra: bytes, timestamp: 0)
        }
        let light = QualityMetrics.ssim(reference, noisy(4))
        let heavy = QualityMetrics.ssim(reference, noisy(40))
        #expect(light > heavy)
        #expect(light < 1)
    }

    private func fmt(_ value: Double) -> String {
        String(format: "%.3f", value)
    }
}
