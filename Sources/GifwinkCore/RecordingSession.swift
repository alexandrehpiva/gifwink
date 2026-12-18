import Foundation

/// The finished, still unsaved, result of a recording.
public struct EncodedRecording: Sendable, Equatable {
    public let gifData: Data
    public let frameCount: Int
    public let duration: TimeInterval
    public let framesPerSecond: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
}

/// Runs one recording: pulls frames from a `FrameSource`, applies pause/resume timing, and feeds
/// a `GIFEncoding`. Encoding happens while recording, so memory stays near the size of the GIF.
public actor RecordingSession {
    public typealias EncoderFactory = @Sendable (EncodingOptions) -> any GIFEncoding
    public typealias Clock = @Sendable () -> TimeInterval

    public private(set) var timeline = RecordingTimeline()

    private let source: any FrameSource
    private let makeEncoder: EncoderFactory
    private let clock: Clock
    private var encoder: (any GIFEncoding)?
    private var consumeTask: Task<Void, Never>?
    private var startTask: Task<AsyncStream<PixelFrame>, any Error>?
    private var stopping = false
    private let onStreamEnded: (@Sendable () -> Void)?
    private var delays = FrameDelayAccumulator()
    private var pending: (frame: PixelFrame, time: TimeInterval)?
    private var lastTime: TimeInterval = 0
    private var frameCount = 0
    private var framesPerSecond = 15
    private var width = 0
    private var height = 0
    private var failure: RecordingFailure?

    /// `onStreamEnded` runs when the source stops delivering frames on its own (for example when the
    /// system ends the capture), so the caller can finish the take instead of showing a stale state.
    public init(
        source: any FrameSource, makeEncoder: @escaping EncoderFactory, clock: @escaping Clock,
        onStreamEnded: (@Sendable () -> Void)? = nil
    ) {
        self.source = source
        self.makeEncoder = makeEncoder
        self.clock = clock
        self.onStreamEnded = onStreamEnded
    }

    public func start(_ configuration: CaptureConfiguration, options: EncodingOptions) async throws {
        guard timeline.state == .idle, startTask == nil else { return }
        encoder = makeEncoder(options)
        framesPerSecond = configuration.framesPerSecond
        let source = self.source
        let task = Task { try await source.start(configuration) }
        startTask = task
        let stream = try await task.value
        guard !stopping else { return }
        timeline.start(at: clock())
        consumeTask = Task { [weak self] in
            for await frame in stream {
                await self?.handle(frame)
            }
            await self?.streamEnded()
        }
    }

    public func pause() {
        timeline.pause(at: clock())
    }

    public func resume() {
        timeline.resume(at: clock())
    }

    public var state: RecordingTimeline.State { timeline.state }

    public func elapsed() -> TimeInterval { timeline.elapsed(at: clock()) }

    /// Stops capture, flushes the last frame and returns the GIF. Throws `.nothingRecorded` for an empty take.
    public func stop() async throws -> EncodedRecording {
        let stopTime = clock()
        stopping = true
        // A stop that arrives while the stream is still starting must wait for it, or the stream would
        // be left running with nobody to stop it.
        _ = try? await startTask?.value
        await source.stop()
        await consumeTask?.value
        consumeTask = nil
        if let failure { throw failure }

        let endTime = timeline.elapsed(at: stopTime)
        timeline.finish()
        try flushPending(endingAt: endTime)
        guard let encoder, frameCount > 0 else { throw RecordingFailure.nothingRecorded }
        do {
            let data = try encoder.finish()
            self.encoder = nil
            return EncodedRecording(
                gifData: data, frameCount: frameCount, duration: max(endTime, lastTime),
                framesPerSecond: framesPerSecond, pixelWidth: width, pixelHeight: height)
        } catch {
            throw RecordingFailure.captureFailed(String(describing: error))
        }
    }

    public func cancel() async {
        stopping = true
        _ = try? await startTask?.value
        await source.stop()
        consumeTask?.cancel()
        consumeTask = nil
        encoder = nil
        pending = nil
    }

    private func streamEnded() {
        if !stopping { onStreamEnded?() }
    }

    private func handle(_ frame: PixelFrame) {
        guard failure == nil, let time = timeline.timelineTime(forFrameAt: frame.timestamp) else { return }
        do {
            try flushPending(endingAt: time)
        } catch {
            failure = .captureFailed(String(describing: error))
            return
        }
        width = frame.width
        height = frame.height
        pending = (frame, time)
    }

    private func flushPending(endingAt endTime: TimeInterval) throws {
        guard let current = pending, let encoder else { return }
        let nominal = 1.0 / Double(max(framesPerSecond, 1))
        let nextTime = max(endTime, current.time + nominal)
        let delay = delays.delay(from: current.time, until: nextTime)
        try encoder.append(current.frame, delayCentiseconds: delay)
        frameCount += 1
        lastTime = nextTime
        pending = nil
    }
}
