import Foundation

public enum GIFEncodingError: Error, Equatable, Sendable {
    /// A frame has other dimensions than the first frame of the same GIF.
    case frameSizeMismatch(expectedWidth: Int, expectedHeight: Int, actualWidth: Int, actualHeight: Int)
    /// A frame has a zero width or height.
    case emptyFrame
    /// GIF stores dimensions in 16 bits.
    case dimensionTooLarge(Int)
    case noFrames
    case alreadyFinished
    case imageDestinationFailed
}
