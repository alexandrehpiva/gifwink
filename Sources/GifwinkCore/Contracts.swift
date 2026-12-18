import CoreGraphics
import Foundation

/// What to capture. `sourceRect` is in points, relative to the display's top-left corner.
public struct CaptureConfiguration: Sendable, Equatable {
    public var displayID: UInt32
    public var sourceRect: CGRect
    public var outputWidth: Int
    public var outputHeight: Int
    public var framesPerSecond: Int
    public var showsCursor: Bool

    public init(
        displayID: UInt32,
        sourceRect: CGRect,
        outputWidth: Int,
        outputHeight: Int,
        framesPerSecond: Int,
        showsCursor: Bool = true
    ) {
        self.displayID = displayID
        self.sourceRect = sourceRect
        self.outputWidth = outputWidth
        self.outputHeight = outputHeight
        self.framesPerSecond = framesPerSecond
        self.showsCursor = showsCursor
    }
}

/// A producer of screen frames. The real one wraps ScreenCaptureKit; tests use a synthetic one.
public protocol FrameSource: Sendable {
    func start(_ configuration: CaptureConfiguration) async throws -> AsyncStream<PixelFrame>
    func stop() async
}

/// Turns frames plus their display time into GIF bytes. One instance encodes one GIF.
public protocol GIFEncoding: AnyObject {
    /// `delayCentiseconds` is how long this frame stays on screen (1/100 s units).
    func append(_ frame: PixelFrame, delayCentiseconds: Int) throws
    func finish() throws -> Data
}

public protocol SettingsStoring: Sendable {
    func load() -> AppSettings
    func save(_ settings: AppSettings)
}

public enum ShortcutRole: UInt32, Sendable, CaseIterable {
    case capture = 1
    case pauseResume = 2
}

public protocol ShortcutRegistering: AnyObject {
    /// Throws `ShortcutError.alreadyInUse` when another app owns the combination.
    func register(_ shortcut: GlobalShortcut, role: ShortcutRole, handler: @escaping @Sendable () -> Void)
        throws
    func unregister(role: ShortcutRole)
}

/// What a finished recording looks like to the UI.
public struct RecordingResult: Sendable, Equatable {
    public let fileURL: URL
    public let byteCount: Int
    public let duration: TimeInterval
    public let framesPerSecond: Int
    public let frameCount: Int
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(
        fileURL: URL, byteCount: Int, duration: TimeInterval, framesPerSecond: Int,
        frameCount: Int, pixelWidth: Int, pixelHeight: Int
    ) {
        self.fileURL = fileURL
        self.byteCount = byteCount
        self.duration = duration
        self.framesPerSecond = framesPerSecond
        self.frameCount = frameCount
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

@MainActor
public protocol ResultPresenting: AnyObject {
    func present(_ result: RecordingResult)
    func presentFailure(_ failure: RecordingFailure)
}

public enum RecordingFailure: Error, Sendable, Equatable {
    case permissionDenied
    case noDisplay
    case diskFull
    case saveFailed(String)
    case captureFailed(String)
    case nothingRecorded
}
