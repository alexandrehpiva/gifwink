import AppKit
import CoreMedia
import GifwinkCore

/// Drives one recording from the shortcut press to the popup: select, record, pause, stop, save, copy.
@MainActor
final class RecordingFlowController {
    enum Phase: Equatable {
        case idle
        case selecting
        case recording
        case paused
        case encoding
    }

    private(set) var phase: Phase = .idle {
        didSet { onPhaseChange?(phase) }
    }
    var onPhaseChange: ((Phase) -> Void)?

    private let model: AppModel
    private let popup: ResultPopupController
    private let showWelcome: () -> Void
    private var selection: SelectionController?
    private let hud: HUDController
    private let outline = FrameOutlineWindow()
    private var session: RecordingSession?
    /// `true` once the capture stream is delivering frames; pause is ignored before that.
    private var isCaptureLive = false
    private var timeline = RecordingTimeline()
    private var selectedRect: CGRect?

    init(model: AppModel, popup: ResultPopupController, showWelcome: @escaping () -> Void) {
        self.model = model
        self.popup = popup
        self.showWelcome = showWelcome
        hud = HUDController(model: model)
        hud.state.onRecord = { [weak self] in self?.selection?.confirm() }
        hud.state.onCancel = { [weak self] in self?.cancelSelection() }
        hud.state.onPause = { [weak self] in self?.togglePause() }
        hud.state.onResume = { [weak self] in self?.togglePause() }
        hud.state.onStop = { [weak self] in self?.stop() }
        hud.state.onDiscard = { [weak self] in self?.discard() }
        hud.state.elapsed = { [weak self] in self?.timeline.elapsed(at: Self.clockNow()) ?? 0 }
    }

    // MARK: Entry points

    func captureShortcutPressed() {
        switch phase {
        case .idle: beginSelection()
        case .selecting: selection?.confirm()
        case .recording, .paused: stop()
        case .encoding: break
        }
    }

    func pauseShortcutPressed() {
        if phase == .recording || phase == .paused { togglePause() }
    }

    func beginSelection() {
        guard phase == .idle else { return }
        model.refreshPermission()
        guard model.permissionGranted else {
            ScreenCapturePermission.request()
            showWelcome()
            return
        }
        let controller = SelectionController(model: model)
        controller.onChange = { [weak self] rect in self?.selectionChanged(rect) }
        controller.onConfirm = { [weak self] rect in self?.startRecording(in: rect) }
        controller.onCancel = { [weak self] in self?.cancelSelection() }
        selection = controller
        hud.state.phase = .ready
        hud.state.detail = model.text(.hudFramesPerSecond, model.settings.framesPerSecond)
        phase = .selecting
        controller.show()
    }

    func cancelSelection() {
        selection?.hide()
        selection = nil
        hud.hide()
        phase = .idle
    }

    // MARK: Recording

    private func selectionChanged(_ rect: CGRect?) {
        guard phase == .selecting else { return }
        if let rect, selection?.isUsable(rect) == true {
            hud.state.detail =
                (selection?.outputPixelSize).map {
                    model.text(.hudDimensions, $0.width, $0.height) + "  "
                        + model.text(.hudFramesPerSecond, model.settings.framesPerSecond)
                } ?? ""
            hud.show(near: rect)
        } else {
            hud.hide()
        }
    }

    private func startRecording(in rect: CGRect) {
        guard phase == .selecting else { return }
        selection?.hide()
        selection = nil
        selectedRect = rect

        let settings = model.settings
        let options = settings.effectiveOptions
        let displays = NSScreen.screens.compactMap(Self.displayInfo)
        guard
            let configuration = ScreenGeometry.configuration(
                selection: rect, displays: displays, framesPerSecond: settings.framesPerSecond,
                scalePercent: options.scalePercent, showsCursor: settings.showsCursor)
        else {
            hud.hide()
            phase = .idle
            popup.present(.noDisplay)
            return
        }

        let session = RecordingSession(
            source: ScreenCaptureFrameSource(), makeEncoder: { NativeGIFEncoder(options: $0) },
            clock: { Self.clockNow() },
            onStreamEnded: { [weak self] in
                Task { @MainActor in self?.stop() }
            })
        self.session = session
        isCaptureLive = false
        outline.show(around: rect)
        outline.setPaused(false)
        hud.state.phase = .recording
        hud.show(near: rect)
        timeline = RecordingTimeline()
        timeline.start(at: Self.clockNow())
        phase = .recording

        Task { @MainActor in
            do {
                try await session.start(configuration, options: options)
                self.isCaptureLive = true
            } catch {
                self.abort(with: (error as? RecordingFailure) ?? .captureFailed(error.localizedDescription))
            }
        }
    }

    func togglePause() {
        guard let session, isCaptureLive else { return }
        switch phase {
        case .recording:
            timeline.pause(at: Self.clockNow())
            phase = .paused
            hud.state.phase = .paused
            outline.setPaused(true)
            Task { await session.pause() }
        case .paused:
            timeline.resume(at: Self.clockNow())
            phase = .recording
            hud.state.phase = .recording
            outline.setPaused(false)
            Task { await session.resume() }
        default:
            break
        }
    }

    func stop() {
        guard let session, phase == .recording || phase == .paused else { return }
        phase = .encoding
        hud.state.phase = .encoding
        outline.hide()
        let settings = model.settings
        Task { @MainActor in
            do {
                let recording = try await session.stop()
                let result = try Self.save(recording, in: settings.saveFolderURL)
                self.finish()
                self.popup.present(result)
            } catch {
                self.abort(with: (error as? RecordingFailure) ?? .captureFailed(error.localizedDescription))
            }
        }
    }

    /// Throws the take away: nothing is encoded, saved or copied.
    func discard() {
        guard phase == .recording || phase == .paused else { return }
        let session = self.session
        Task { await session?.cancel() }
        finish()
    }

    // MARK: Helpers

    private func finish() {
        hud.hide()
        outline.hide()
        session = nil
        selectedRect = nil
        phase = .idle
    }

    private func abort(with failure: RecordingFailure) {
        let session = self.session
        Task { await session?.cancel() }
        finish()
        popup.present(failure)
    }

    private static func save(_ recording: EncodedRecording, in folder: URL) throws -> RecordingResult {
        let url = try saveKeepingTake(recording.gifData, preferred: folder)
        GIFClipboard.copy(gifData: recording.gifData, fileURL: url)
        return RecordingResult(
            fileURL: url, byteCount: recording.gifData.count, duration: recording.duration,
            framesPerSecond: recording.framesPerSecond, frameCount: recording.frameCount,
            pixelWidth: recording.pixelWidth, pixelHeight: recording.pixelHeight)
    }

    /// Writes to the chosen folder and, if that fails, to the default folder and then the temporary
    /// folder, so a finished take is never thrown away because of a bad destination.
    private static func saveKeepingTake(_ data: Data, preferred: URL) throws -> URL {
        let fallbacks = [AppSettings.defaultSaveFolder, FileManager.default.temporaryDirectory]
        var lastError: Error?
        for folder in [preferred] + fallbacks {
            do {
                return try GIFFileWriter.save(data, in: folder)
            } catch {
                lastError = error
            }
        }
        throw lastError ?? RecordingFailure.captureFailed("save")
    }

    nonisolated static func clockNow() -> TimeInterval {
        CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()))
    }

    private static func displayInfo(for screen: NSScreen) -> DisplayInfo? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else {
            return nil
        }
        return DisplayInfo(
            id: number.uint32Value, frame: screen.frame, backingScale: screen.backingScaleFactor)
    }
}
