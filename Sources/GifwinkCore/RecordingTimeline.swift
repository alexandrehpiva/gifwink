import Foundation

/// Maps raw frame timestamps to a gap-free timeline that skips paused periods.
///
/// Frames captured while paused are rejected. Frames captured after a pause are shifted back by the
/// total paused time before them, so the GIF neither stalls nor repeats a frame across the pause.
public struct RecordingTimeline: Sendable {
    public enum State: Sendable, Equatable {
        case idle
        case recording
        case paused
        case finished
    }

    public private(set) var state: State = .idle
    private var startTime: TimeInterval = 0
    private var closedPauses: [ClosedRange<TimeInterval>] = []
    private var openPauseStart: TimeInterval?

    public init() {}

    public mutating func start(at now: TimeInterval) {
        guard state == .idle else { return }
        startTime = now
        state = .recording
    }

    public mutating func pause(at now: TimeInterval) {
        guard state == .recording else { return }
        openPauseStart = max(now, startTime)
        state = .paused
    }

    public mutating func resume(at now: TimeInterval) {
        guard state == .paused, let pauseStart = openPauseStart else { return }
        closedPauses.append(pauseStart...max(now, pauseStart))
        openPauseStart = nil
        state = .recording
    }

    public mutating func finish() {
        guard state == .recording || state == .paused else { return }
        state = .finished
    }

    /// Timeline seconds for a frame captured at `timestamp`, or `nil` when the frame must be dropped.
    public func timelineTime(forFrameAt timestamp: TimeInterval) -> TimeInterval? {
        guard timestamp >= startTime else { return nil }
        if let openPauseStart, timestamp >= openPauseStart { return nil }
        for pause in closedPauses where pause.contains(timestamp) { return nil }
        return timestamp - startTime - pausedDuration(before: timestamp)
    }

    /// Recording time shown on the HUD: real time since start minus the paused time so far.
    public func elapsed(at now: TimeInterval) -> TimeInterval {
        guard state != .idle else { return 0 }
        let upper = openPauseStart.map { min(now, $0) } ?? now
        return max(0, upper - startTime - pausedDuration(before: upper))
    }

    private func pausedDuration(before timestamp: TimeInterval) -> TimeInterval {
        closedPauses.reduce(0) { total, pause in
            guard pause.lowerBound < timestamp else { return total }
            return total + (min(pause.upperBound, timestamp) - pause.lowerBound)
        }
    }
}

/// Turns a series of timeline times into GIF delays in centiseconds without drift.
///
/// Each frame's delay is the difference between rounded cumulative times, so rounding errors never
/// accumulate over a long recording.
public struct FrameDelayAccumulator: Sendable {
    private var emittedCentiseconds = 0

    public init() {}

    /// Delay for a frame shown from `time` until `nextTime`.
    public mutating func delay(from time: TimeInterval, until nextTime: TimeInterval) -> Int {
        let start = max(emittedCentiseconds, Int((time * 100).rounded()))
        let end = Int((nextTime * 100).rounded())
        let delay = max(end - start, 1)
        emittedCentiseconds = start + delay
        return delay
    }
}
