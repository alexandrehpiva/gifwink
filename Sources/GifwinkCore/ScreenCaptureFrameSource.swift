import CoreMedia
import CoreVideo
import Foundation
@preconcurrency import ScreenCaptureKit

/// Captures one display region with ScreenCaptureKit and delivers BGRA frames.
/// The app's own windows (selection frame, HUD, popups) are excluded from the capture.
public final class ScreenCaptureFrameSource: NSObject, FrameSource, @unchecked Sendable {
    // Invariant: `state` is only touched while holding `lock`. The sample and delegate queues read the
    // continuation through `currentContinuation()`; start() and stop() write it through the same lock.
    private struct State {
        var stream: SCStream?
        var continuation: AsyncStream<PixelFrame>.Continuation?
    }
    private let lock = NSLock()
    private var state = State()

    private func withState<T>(_ body: (inout State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&state)
    }

    private func currentContinuation() -> AsyncStream<PixelFrame>.Continuation? {
        withState { $0.continuation }
    }
    private let sampleQueue = DispatchQueue(label: "gifwink.capture.samples", qos: .userInteractive)
    private let ownProcessID: pid_t

    public init(ownProcessID: pid_t = ProcessInfo.processInfo.processIdentifier) {
        self.ownProcessID = ownProcessID
        super.init()
    }

    public func start(_ configuration: CaptureConfiguration) async throws -> AsyncStream<PixelFrame> {
        guard ScreenCapturePermission.isGranted else { throw RecordingFailure.permissionDenied }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == configuration.displayID }) else {
            throw RecordingFailure.noDisplay
        }
        let ownApplications = content.applications.filter { $0.processID == ownProcessID }
        let filter = SCContentFilter(
            display: display, excludingApplications: ownApplications, exceptingWindows: [])

        let streamConfiguration = SCStreamConfiguration()
        streamConfiguration.sourceRect = configuration.sourceRect
        streamConfiguration.width = configuration.outputWidth
        streamConfiguration.height = configuration.outputHeight
        streamConfiguration.minimumFrameInterval = CMTime(
            value: 1, timescale: CMTimeScale(max(configuration.framesPerSecond, 1)))
        streamConfiguration.pixelFormat = kCVPixelFormatType_32BGRA
        streamConfiguration.showsCursor = configuration.showsCursor
        streamConfiguration.queueDepth = 6
        streamConfiguration.scalesToFit = true

        let (frames, continuation) = AsyncStream<PixelFrame>.makeStream(bufferingPolicy: .bufferingNewest(12))
        withState { $0.continuation = continuation }
        let stream = SCStream(filter: filter, configuration: streamConfiguration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
        do {
            try await stream.startCapture()
        } catch {
            withState { $0.continuation = nil }
            continuation.finish()
            throw RecordingFailure.captureFailed(error.localizedDescription)
        }
        withState { $0.stream = stream }
        return frames
    }

    public func stop() async {
        let (stream, continuation) = withState {
            state -> (SCStream?, AsyncStream<PixelFrame>.Continuation?) in
            defer { state = State() }
            return (state.stream, state.continuation)
        }
        if let stream { try? await stream.stopCapture() }
        continuation?.finish()
    }

    /// Copies the pixel buffer into a tightly packed array (row padding removed).
    static func makeFrame(from sampleBuffer: CMSampleBuffer) -> PixelFrame? {
        guard CMSampleBufferIsValid(sampleBuffer),
            let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let packedRow = width * 4
        var bytes = [UInt8](repeating: 0, count: packedRow * height)
        bytes.withUnsafeMutableBytes { destination in
            for row in 0..<height {
                memcpy(
                    destination.baseAddress!.advanced(by: row * packedRow), base.advanced(by: row * rowBytes),
                    packedRow)
            }
        }
        let timestamp = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        return PixelFrame(width: width, height: height, bgra: bytes, timestamp: timestamp)
    }

    /// `true` for a sample that carries a new picture (ScreenCaptureKit also sends idle/blank status samples).
    static func isCompleteFrame(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let first = attachments.first,
            let rawStatus = first[.status] as? Int,
            let status = SCFrameStatus(rawValue: rawStatus)
        else { return false }
        return status == .complete
    }
}

extension ScreenCaptureFrameSource: SCStreamOutput, SCStreamDelegate {
    public func stream(
        _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType
    ) {
        guard type == .screen, Self.isCompleteFrame(sampleBuffer),
            let frame = Self.makeFrame(from: sampleBuffer)
        else { return }
        currentContinuation()?.yield(frame)
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        currentContinuation()?.finish()
    }
}
