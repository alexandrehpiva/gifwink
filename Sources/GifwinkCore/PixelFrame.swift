import Foundation

/// One captured image in 8-bit BGRA order (the native ScreenCaptureKit layout),
/// tightly packed: `bgra.count == width * height * 4`.
public struct PixelFrame: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let bgra: [UInt8]
    /// Seconds on a monotonic clock. Only differences are meaningful.
    public let timestamp: TimeInterval

    public init(width: Int, height: Int, bgra: [UInt8], timestamp: TimeInterval) {
        precondition(bgra.count == width * height * 4, "pixel buffer does not match dimensions")
        self.width = width
        self.height = height
        self.bgra = bgra
        self.timestamp = timestamp
    }
}
