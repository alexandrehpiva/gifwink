import AppKit
import CoreMedia
import Foundation
import GifwinkCore

/// `--capture-test <seconds> <x> <y> <width> <height> <output.gif>`: records a fixed region of the main
/// display with the same pipeline as the app and writes the GIF. Prints measured frame statistics.
/// The region is in points from the top-left of the main display.
enum CaptureTest {
    static func run(arguments: [String]) -> Int32 {
        guard arguments.count == 6, let seconds = Double(arguments[0]), let x = Double(arguments[1]),
            let y = Double(arguments[2]), let width = Double(arguments[3]), let height = Double(arguments[4])
        else {
            FileHandle.standardError.write(
                Data("usage: --capture-test <seconds> <x> <y> <width> <height> <output.gif>\n".utf8))
            return 2
        }
        let output = URL(fileURLWithPath: arguments[5])
        guard ScreenCapturePermission.isGranted else {
            print("screen-recording: denied")
            return 1
        }

        var exitCode: Int32 = 0
        let finished = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                let settings = AppSettings()
                let options = settings.effectiveOptions
                let displayID = CGMainDisplayID()
                let configuration = CaptureConfiguration(
                    displayID: displayID, sourceRect: CGRect(x: x, y: y, width: width, height: height),
                    outputWidth: Int(width), outputHeight: Int(height),
                    framesPerSecond: settings.framesPerSecond,
                    showsCursor: true)
                let clock: @Sendable () -> TimeInterval = {
                    CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()))
                }
                let session = RecordingSession(
                    source: ScreenCaptureFrameSource(), makeEncoder: { NativeGIFEncoder(options: $0) },
                    clock: clock)
                try await session.start(configuration, options: options)
                try await Task.sleep(for: .seconds(seconds))
                let recording = try await session.stop()
                try recording.gifData.write(to: output, options: .atomic)
                let fps = Double(recording.frameCount) / max(recording.duration, 0.001)
                print("frames: \(recording.frameCount)")
                print(String(format: "duration: %.2f s", recording.duration))
                print(String(format: "effective-fps: %.1f (requested %d)", fps, settings.framesPerSecond))
                print("size: \(recording.pixelWidth)x\(recording.pixelHeight)")
                print("bytes: \(recording.gifData.count)")
            } catch {
                print("failed: \(error)")
                exitCode = 1
            }
            finished.signal()
        }
        finished.wait()
        return exitCode
    }
}

/// `--capture-rate <seconds> <x> <y> <width> <height> <fps>`: counts the frames ScreenCaptureKit delivers for
/// a region, without encoding. Use it to check the real frame rate of a machine.
enum CaptureRate {
    static func run(arguments: [String]) -> Int32 {
        guard arguments.count == 6, let seconds = Double(arguments[0]), let x = Double(arguments[1]),
            let y = Double(arguments[2]), let width = Double(arguments[3]), let height = Double(arguments[4]),
            let fps = Int(arguments[5])
        else {
            FileHandle.standardError.write(
                Data("usage: --capture-rate <seconds> <x> <y> <width> <height> <fps>\n".utf8))
            return 2
        }
        var exitCode: Int32 = 0
        let finished = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                let source = ScreenCaptureFrameSource()
                let configuration = CaptureConfiguration(
                    displayID: CGMainDisplayID(),
                    sourceRect: CGRect(x: x, y: y, width: width, height: height),
                    outputWidth: Int(width), outputHeight: Int(height), framesPerSecond: fps)
                let stream = try await source.start(configuration)
                let counter = Task { () -> (Int, TimeInterval, TimeInterval) in
                    var count = 0
                    var first = 0.0
                    var last = 0.0
                    for await frame in stream {
                        if count == 0 { first = frame.timestamp }
                        last = frame.timestamp
                        count += 1
                    }
                    return (count, first, last)
                }
                try await Task.sleep(for: .seconds(seconds))
                await source.stop()
                let (count, first, last) = await counter.value
                let span = max(last - first, 0.001)
                print(
                    "frames: \(count) in \(String(format: "%.2f", span)) s -> \(String(format: "%.1f", Double(count - 1) / span)) fps (requested \(fps))"
                )
            } catch {
                print("failed: \(error)")
                exitCode = 1
            }
            finished.signal()
        }
        finished.wait()
        return exitCode
    }
}
