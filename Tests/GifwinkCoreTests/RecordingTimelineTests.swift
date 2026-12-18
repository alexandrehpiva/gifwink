import Testing

@testable import GifwinkCore

@Suite("Recording timeline")
struct RecordingTimelineTests {
    @Test("Given a running recording, when a frame arrives, then its time is relative to the start")
    func timeIsRelativeToStart() {
        var timeline = RecordingTimeline()
        timeline.start(at: 100)
        #expect(timeline.timelineTime(forFrameAt: 100.5) == 0.5)
    }

    @Test("Given a paused recording, when a frame arrives during the pause, then it is dropped")
    func dropsFramesWhilePaused() {
        var timeline = RecordingTimeline()
        timeline.start(at: 0)
        timeline.pause(at: 2)
        #expect(timeline.timelineTime(forFrameAt: 3) == nil)
        timeline.resume(at: 5)
        #expect(timeline.timelineTime(forFrameAt: 3) == nil)
    }

    @Test("Given a pause from 2 to 5, when the next frame lands at 5.1, then the timeline has no hole")
    func pauseLeavesNoHole() {
        var timeline = RecordingTimeline()
        timeline.start(at: 0)
        timeline.pause(at: 2)
        timeline.resume(at: 5)
        let before = timeline.timelineTime(forFrameAt: 1.9)
        let after = timeline.timelineTime(forFrameAt: 5.1)
        #expect(before == 1.9)
        let gap = (after ?? 0) - (before ?? 0)
        #expect(abs(gap - 0.2) < 1e-9)
    }

    @Test("Given two pauses, when frames arrive after both, then both are subtracted")
    func twoPausesAccumulate() {
        var timeline = RecordingTimeline()
        timeline.start(at: 0)
        timeline.pause(at: 1)
        timeline.resume(at: 2)
        timeline.pause(at: 3)
        timeline.resume(at: 5)
        let time = timeline.timelineTime(forFrameAt: 6) ?? -1
        #expect(abs(time - 3) < 1e-9)
    }

    @Test("Given a late frame captured before the pause, when it is delivered after pause(), then it is kept")
    func lateFrameBeforePauseIsKept() {
        var timeline = RecordingTimeline()
        timeline.start(at: 0)
        timeline.pause(at: 2)
        #expect(timeline.timelineTime(forFrameAt: 1.95) == 1.95)
    }

    @Test("Given a pause in progress, when elapsed is read, then it stays frozen")
    func elapsedFreezesWhilePaused() {
        var timeline = RecordingTimeline()
        timeline.start(at: 0)
        timeline.pause(at: 4)
        #expect(timeline.elapsed(at: 10) == 4)
        timeline.resume(at: 10)
        #expect(abs(timeline.elapsed(at: 12) - 6) < 1e-9)
    }

    @Test("Given an idle timeline, when pause is called, then nothing changes")
    func invalidTransitionsAreIgnored() {
        var timeline = RecordingTimeline()
        timeline.pause(at: 1)
        timeline.resume(at: 2)
        #expect(timeline.state == .idle)
    }
}

@Suite("Frame delay accumulator")
struct FrameDelayAccumulatorTests {
    @Test("Given 15 fps frames, when delays are summed, then the total matches the real duration")
    func noDriftOverLongRecording() {
        var accumulator = FrameDelayAccumulator()
        let interval = 1.0 / 15.0
        var total = 0
        for index in 0..<1500 {
            total += accumulator.delay(from: Double(index) * interval, until: Double(index + 1) * interval)
        }
        #expect(total == 10000)
    }

    @Test("Given a very short gap, when the delay is computed, then it is at least one centisecond")
    func minimumDelay() {
        var accumulator = FrameDelayAccumulator()
        #expect(accumulator.delay(from: 0, until: 0.001) >= 1)
    }
}
