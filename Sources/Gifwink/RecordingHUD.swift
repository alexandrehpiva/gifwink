import AppKit
import GifwinkCore
import SwiftUI

enum HUDPhase: Equatable {
    case ready
    case recording
    case paused
    case encoding
}

@MainActor
final class HUDState: ObservableObject {
    @Published var phase: HUDPhase = .ready
    @Published var detail: String = ""
    var elapsed: () -> TimeInterval = { 0 }
    var onRecord: () -> Void = {}
    var onCancel: () -> Void = {}
    var onPause: () -> Void = {}
    var onResume: () -> Void = {}
    var onStop: () -> Void = {}
    var onDiscard: () -> Void = {}
}

/// The floating control bar: Record/Cancel before recording, Pause/Stop while recording.
@MainActor
final class HUDController {
    let state = HUDState()
    private let model: AppModel
    private var panel: NSPanel?
    private let hosting: NSHostingView<HUDView>

    init(model: AppModel) {
        self.model = model
        hosting = NSHostingView(rootView: HUDView(state: state, model: model))
        hosting.setFrameSize(hosting.fittingSize)
    }

    func show(near selection: CGRect) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        reposition(near: selection)
        panel.orderFrontRegardless()
    }

    func reposition(near selection: CGRect) {
        guard let panel else { return }
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let screen =
            NSScreen.screens.first {
                $0.frame.intersects(selection)
                    && $0.frame.contains(CGPoint(x: selection.midX, y: selection.midY))
            }
            ?? NSScreen.main ?? NSScreen.screens[0]
        let frame = HUDPlacement.frame(hudSize: size, selection: selection, visibleFrame: screen.visibleFrame)
        panel.setFrame(frame, display: true)
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    private func makePanel() -> NSPanel {
        let panel = HUDPanel(
            contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        return panel
    }
}

private final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
}

struct HUDView: View {
    @ObservedObject var state: HUDState
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            switch state.phase {
            case .ready: readyControls
            case .recording, .paused: recordingControls
            case .encoding: encodingControls
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: 60)
        .background(background)
        .overlay(Capsule().stroke(Color.hairline.opacity(0.6), lineWidth: 1))
        .padding(Theme.Spacing.s)
        .fixedSize()
    }

    @ViewBuilder private var background: some View {
        if reduceTransparency {
            Capsule().fill(Color.surface)
        } else {
            Capsule().fill(.regularMaterial)
        }
    }

    private var readyControls: some View {
        Group {
            Button(action: state.onRecord) {
                Label(model.text(.hudRecord), systemImage: "record.circle.fill")
            }
            .buttonStyle(RecordButtonStyle())
            .accessibilityLabel(model.text(.hudRecord))
            .help(Text(verbatim: model.text(.hudRecord) + " (Return)"))

            Button(model.text(.hudCancel), action: state.onCancel)
                .buttonStyle(QuietButtonStyle())
                .accessibilityLabel(model.text(.hudCancel))
                .help(Text(verbatim: model.text(.hudCancel) + " (Esc)"))

            if !state.detail.isEmpty {
                Text(verbatim: state.detail)
                    .font(.system(.callout, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }

    private var recordingControls: some View {
        Group {
            HStack(spacing: Theme.Spacing.s) {
                Circle()
                    .fill(state.phase == .paused ? Color.pausedTint : Color.recording)
                    .frame(width: 12, height: 12)
                    .opacity(reduceMotion || state.phase == .paused ? 1 : 0.9)
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    Text(verbatim: Formatting.clock(state.elapsed()))
                        .font(.system(.title3, design: .rounded).monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityLabel(
                            model.text(.hudElapsedAccessibility, Formatting.clock(state.elapsed())))
                }
                Text(state.phase == .paused ? model.text(.hudPaused) : model.text(.hudRecording))
                    .font(.system(.callout, design: .rounded))
                    .foregroundStyle(state.phase == .paused ? Color.pausedTint : Color.textSecondary)
            }
            .accessibilityElement(children: .combine)

            if state.phase == .paused {
                Button(action: state.onResume) {
                    Label(model.text(.hudResume), systemImage: "play.fill")
                }
                .buttonStyle(QuietButtonStyle(prominent: true))
                .accessibilityLabel(model.text(.hudResume))
            } else {
                Button(action: state.onPause) {
                    Label(model.text(.hudPause), systemImage: "pause.fill")
                }
                .buttonStyle(QuietButtonStyle(prominent: true))
                .accessibilityLabel(model.text(.hudPause))
            }

            Button(action: state.onStop) {
                Label(model.text(.hudStop), systemImage: "stop.fill")
            }
            .buttonStyle(RecordButtonStyle())
            .accessibilityLabel(model.text(.hudStop))

            Button(action: state.onDiscard) {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: Theme.minimumTarget, height: Theme.minimumTarget)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(0.75)
            .accessibilityLabel(model.text(.hudDiscard))
            .help(Text(verbatim: model.text(.hudDiscard)))
        }
    }

    private var encodingControls: some View {
        HStack(spacing: Theme.Spacing.s) {
            ProgressView().controlSize(.small)
            Text(model.text(.hudEncoding))
                .font(.system(.callout, design: .rounded))
                .foregroundStyle(Color.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct RecordButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.callout, design: .rounded).weight(.semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, Theme.Spacing.l)
            .frame(minHeight: Theme.minimumTarget)
            .background(Capsule().fill(Color.recordingFill))
            .opacity(configuration.isPressed ? 0.82 : 1)
            .contentShape(Capsule())
    }
}

struct QuietButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.callout, design: .rounded).weight(prominent ? .semibold : .regular))
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: Theme.minimumTarget)
            .background(Capsule().fill(prominent ? Color.surfaceRaised : Color.clear))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

/// A click-through frame drawn just outside the capture rectangle while recording.
@MainActor
final class FrameOutlineWindow {
    private let window: NSWindow
    private let view = OutlineView()

    init() {
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .statusBar
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.contentView = view
    }

    func show(around rect: CGRect) {
        window.setFrame(rect.insetBy(dx: -OutlineView.inset, dy: -OutlineView.inset), display: true)
        window.orderFrontRegardless()
    }

    func setPaused(_ paused: Bool) {
        view.paused = paused
    }

    func hide() {
        window.orderOut(nil)
    }
}

private final class OutlineView: NSView {
    static let inset: CGFloat = 5
    var paused = false {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2)
        path.lineWidth = 3
        if paused {
            path.setLineDash([8, 6], count: 2, phase: 0)
            Theme.Palette.paused.setStroke()
        } else {
            Theme.Palette.recording.setStroke()
        }
        path.stroke()
    }
}
