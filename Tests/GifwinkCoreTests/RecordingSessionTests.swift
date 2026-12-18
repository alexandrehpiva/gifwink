import Foundation
import Testing

@testable import GifwinkCore

/// A frame source the test drives by hand, one frame at a time.
final class ScriptedFrameSource: FrameSource, @unchecked Sendable {
    // Invariant: only touched from the test's own sequential flow and the session actor's stop(),
    // which never overlap with `emit`.
    private var continuation: AsyncStream<PixelFrame>.Continuation?
    private(set) var started = false

    func start(_ configuration: CaptureConfiguration) async throws -> AsyncStream<PixelFrame> {
        started = true
        return AsyncStream { continuation in self.continuation = continuation }
    }

    func stop() async {
        continuation?.finish()
    }

    func emit(_ frame: PixelFrame) {
        continuation?.yield(frame)
    }
}

final class ManualClock: @unchecked Sendable {
    // Invariant: set by the test between awaits; read by the session actor only after the test awaits it.
    private let lock = NSLock()
    private var value: TimeInterval = 0

    var now: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ time: TimeInterval) {
        lock.lock()
        value = time
        lock.unlock()
    }
}

func solidFrame(red: UInt8, green: UInt8, blue: UInt8, at timestamp: TimeInterval) -> PixelFrame {
    let width = 40
    let height = 30
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    for index in 0..<(width * height) {
        bytes[index * 4] = blue
        bytes[index * 4 + 1] = green
        bytes[index * 4 + 2] = red
    }
    return PixelFrame(width: width, height: height, bgra: bytes, timestamp: timestamp)
}

@Suite("Recording session")
struct RecordingSessionTests {
    private func makeConfiguration() -> CaptureConfiguration {
        CaptureConfiguration(
            displayID: 1, sourceRect: CGRect(x: 0, y: 0, width: 40, height: 30), outputWidth: 40,
            outputHeight: 30, framesPerSecond: 10)
    }

    private func pixel(of frame: PixelFrame) -> (UInt8, UInt8, UInt8) {
        (frame.bgra[2], frame.bgra[1], frame.bgra[0])
    }

    @Test(
        "Given a pause in the middle, when the take is stopped, then the GIF has no hole and no repeated frame"
    )
    func pauseAndResumeProduceContinuousGIF() async throws {
        let source = ScriptedFrameSource()
        let clock = ManualClock()
        let session = RecordingSession(
            source: source,
            makeEncoder: { NativeGIFEncoder(options: $0) },
            clock: { clock.now })

        clock.set(0)
        try await session.start(makeConfiguration(), options: QualityPreset.best.options)
        source.emit(solidFrame(red: 200, green: 0, blue: 0, at: 0.0))
        source.emit(solidFrame(red: 0, green: 200, blue: 0, at: 0.1))
        source.emit(solidFrame(red: 0, green: 0, blue: 200, at: 0.2))
        try await Task.sleep(for: .milliseconds(100))

        clock.set(0.25)
        await session.pause()
        source.emit(solidFrame(red: 255, green: 255, blue: 255, at: 0.3))  // captured while paused
        try await Task.sleep(for: .milliseconds(100))

        clock.set(0.5)
        await session.resume()
        source.emit(solidFrame(red: 200, green: 200, blue: 0, at: 0.55))
        source.emit(solidFrame(red: 0, green: 200, blue: 200, at: 0.65))
        try await Task.sleep(for: .milliseconds(100))

        clock.set(0.8)
        let recording = try await session.stop()

        #expect(recording.frameCount == 5)
        let decoded = try #require(decodeWithImageIO(recording.gifData))
        #expect(decoded.frames.count == 5)
        #expect(decoded.delaysCentiseconds == [10, 10, 10, 10, 15])
        #expect(decoded.delaysCentiseconds.reduce(0, +) == 55)
        let colors = decoded.frames.map(pixel(of:))
        #expect(Set(colors.map { "\($0)" }).count == 5, "no frame is repeated")
        #expect(!colors.contains { $0.0 > 240 && $0.1 > 240 && $0.2 > 240 }, "the paused frame is absent")
        #expect(decoded.loopCount == 0)
    }

    @Test("Given nothing was captured, when the take is stopped, then it reports nothingRecorded")
    func emptyTakeFails() async throws {
        let source = ScriptedFrameSource()
        let session = RecordingSession(
            source: source, makeEncoder: { NativeGIFEncoder(options: $0) }, clock: { 0 })
        try await session.start(makeConfiguration(), options: QualityPreset.balanced.options)
        await #expect(throws: RecordingFailure.nothingRecorded) {
            _ = try await session.stop()
        }
    }

    @Test("Given a stop while paused, when the GIF is built, then the paused time is not counted")
    func stopWhilePausedExcludesPause() async throws {
        let source = ScriptedFrameSource()
        let clock = ManualClock()
        let session = RecordingSession(
            source: source, makeEncoder: { NativeGIFEncoder(options: $0) }, clock: { clock.now })
        try await session.start(makeConfiguration(), options: QualityPreset.balanced.options)
        source.emit(solidFrame(red: 10, green: 10, blue: 200, at: 0))
        source.emit(solidFrame(red: 200, green: 10, blue: 10, at: 0.5))
        try await Task.sleep(for: .milliseconds(100))
        clock.set(1.0)
        await session.pause()
        clock.set(9.0)
        let recording = try await session.stop()
        let decoded = try #require(decodeWithImageIO(recording.gifData))
        #expect(decoded.delaysCentiseconds.reduce(0, +) == 100)
    }
}

/// A source whose start takes a while, to exercise a stop that arrives before the stream is up.
final class SlowStartFrameSource: FrameSource, @unchecked Sendable {
    // Invariant: counters are only read by the test after the session calls have returned.
    private let lock = NSLock()
    private var startCount = 0
    private var stopCount = 0

    var counts: (started: Int, stopped: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (startCount, stopCount)
    }

    func start(_ configuration: CaptureConfiguration) async throws -> AsyncStream<PixelFrame> {
        try await Task.sleep(for: .milliseconds(150))
        lock.withLock { startCount += 1 }
        return AsyncStream { _ in }
    }

    func stop() async {
        lock.withLock { stopCount += 1 }
    }
}

@Suite("Recording session start and stop races")
struct RecordingSessionRaceTests {
    @Test(
        "Given a stop that arrives while the stream is starting, when it settles, then the stream is stopped")
    func stopDuringStart() async throws {
        let source = SlowStartFrameSource()
        let session = RecordingSession(
            source: source, makeEncoder: { NativeGIFEncoder(options: $0) }, clock: { 0 })
        let configuration = CaptureConfiguration(
            displayID: 1, sourceRect: CGRect(x: 0, y: 0, width: 40, height: 30), outputWidth: 40,
            outputHeight: 30, framesPerSecond: 10)
        async let starting: Void = session.start(configuration, options: QualityPreset.balanced.options)
        try await Task.sleep(for: .milliseconds(30))
        await #expect(throws: RecordingFailure.self) { try await session.stop() }
        try await starting
        let counts = source.counts
        #expect(counts.started == 1)
        #expect(counts.stopped == 1)
    }
}
