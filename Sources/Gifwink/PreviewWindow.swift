import AppKit
import GifwinkCore
import SwiftUI
import UniformTypeIdentifiers

/// Opens the saved GIF in a window with the actions people want next.
@MainActor
final class PreviewWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show(_ result: RecordingResult) {
        window?.close()
        let view = PreviewView(model: model, result: result) { [weak self] in self?.window?.close() }
        let hosting = NSHostingController(rootView: view)
        let imageSize = CGSize(width: result.pixelWidth, height: result.pixelHeight)
        let scale = min(1, 720 / max(imageSize.width, 1), 480 / max(imageSize.height, 1))
        let size = CGSize(
            width: max(imageSize.width * scale, 420) + Theme.Spacing.xl * 2,
            height: imageSize.height * scale + 130)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = model.text(.previewTitle)
        window.contentViewController = hosting
        window.setContentSize(size)
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}

struct AnimatedGIFView: NSViewRepresentable {
    let url: URL
    let accessibilityText: String

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(contentsOf: url)
        view.animates = true
        view.imageScaling = .scaleProportionallyUpOrDown
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.setAccessibilityLabel(accessibilityText)
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {}
}

struct PreviewView: View {
    @ObservedObject var model: AppModel
    let result: RecordingResult
    let close: () -> Void
    @State private var confirmingDelete = false
    @State private var copied = false

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            AnimatedGIFView(url: result.fileURL, accessibilityText: result.fileURL.lastPathComponent)
                .frame(minWidth: 320, minHeight: 180)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.medium).fill(Color.surfaceRaised))
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.medium))

            Text(verbatim: details)
                .font(.callout)
                .foregroundStyle(Color.textSecondary)

            HStack(spacing: Theme.Spacing.s) {
                Button(copied ? model.text(.previewCopied) : model.text(.previewCopy), action: copy)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.brandAccent)
                    .controlSize(.large)
                Button(model.text(.previewReveal), action: reveal).controlSize(.large)
                Button(model.text(.previewSaveAs), action: saveAs).controlSize(.large)
                Spacer()
                Button(model.text(.previewDelete), role: .destructive) { confirmingDelete = true }
                    .controlSize(.large)
                Button(model.text(.previewClose), action: close)
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)
            }
        }
        .padding(Theme.Spacing.xl)
        .confirmationDialog(
            model.text(.previewDeleteTitle), isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button(model.text(.previewDelete), role: .destructive, action: trash)
        } message: {
            Text(model.text(.previewDeleteBody))
        }
    }

    private var details: String {
        model.text(
            .popupDetails, Formatting.fileSize(result.byteCount),
            Formatting.duration(result.duration, secondsSuffix: model.text(.secondsSuffix)),
            result.framesPerSecond)
    }

    private func copy() {
        guard let data = try? Data(contentsOf: result.fileURL) else { return }
        GIFClipboard.copy(gifData: data, fileURL: result.fileURL)
        copied = true
    }

    private func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([result.fileURL])
    }

    private func saveAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = result.fileURL.lastPathComponent
        guard panel.runModal() == .OK, let target = panel.url else { return }
        guard target.standardizedFileURL != result.fileURL.standardizedFileURL else { return }
        do {
            _ = try FileManager.default.replaceItemAt(target, withItemAt: try stagedCopy())
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func stagedCopy() throws -> URL {
        let staged = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.copyItem(at: result.fileURL, to: staged)
        return staged
    }

    private func trash() {
        do {
            try FileManager.default.trashItem(at: result.fileURL, resultingItemURL: nil)
            close()
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
