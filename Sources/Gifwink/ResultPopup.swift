import AppKit
import GifwinkCore

/// The temporary card at the right edge of the screen that confirms a copied GIF (or an error).
@MainActor
final class ResultPopupController {
    private let model: AppModel
    private var panel: PopupPanel?
    private let onOpenPreview: (RecordingResult) -> Void
    private let onOpenPermissionSettings: () -> Void

    init(
        model: AppModel, onOpenPreview: @escaping (RecordingResult) -> Void,
        onOpenPermissionSettings: @escaping () -> Void
    ) {
        self.model = model
        self.onOpenPreview = onOpenPreview
        self.onOpenPermissionSettings = onOpenPermissionSettings
    }

    func present(_ result: RecordingResult) {
        let details = model.text(
            .popupDetails, Formatting.fileSize(result.byteCount),
            Formatting.duration(result.duration, secondsSuffix: model.text(.secondsSuffix)),
            result.framesPerSecond)
        let content = PopupContentView(
            kind: .success(
                url: result.fileURL, pixelSize: CGSize(width: result.pixelWidth, height: result.pixelHeight)),
            title: model.text(.popupCopied), detail: details, hint: model.text(.popupPreviewHint),
            accessibilityText: model.text(.popupAccessibility, details),
            dismissLabel: model.text(.popupDismissAccessibility), linger: PopupLingerPolicy())
        content.onActivate = { [weak self] in
            self?.dismiss(animated: true)
            self?.onOpenPreview(result)
        }
        show(content)
        announce(model.text(.popupCopied))
    }

    func present(_ failure: RecordingFailure) {
        let content = PopupContentView(
            kind: .failure, title: model.text(.popupErrorTitle), detail: model.message(for: failure),
            hint: "",
            accessibilityText: model.message(for: failure),
            dismissLabel: model.text(.popupDismissAccessibility),
            linger: PopupLingerPolicy(lingerSeconds: 8))
        content.onActivate = { [weak self] in
            self?.dismiss(animated: true)
            if failure == .permissionDenied { self?.onOpenPermissionSettings() }
        }
        show(content)
        announce(model.message(for: failure))
    }

    func dismiss(animated: Bool) {
        guard let panel else { return }
        self.panel = nil
        panel.contentViewAsPopup?.stopTimer()
        guard animated else {
            panel.orderOut(nil)
            return
        }
        let offset: CGFloat = Theme.Motion.reduced ? 0 : 28
        NSAnimationContext.runAnimationGroup(
            { context in
                context.duration = Theme.Motion.reduced ? Theme.Motion.quickFade : 0.2
                panel.animator().alphaValue = 0
                var frame = panel.frame
                frame.origin.x += offset
                panel.animator().setFrame(frame, display: true)
            },
            completionHandler: { panel.orderOut(nil) })
    }

    private func show(_ content: PopupContentView) {
        dismiss(animated: false)
        let screen = Self.screenUnderPointer()
        let size = content.fittingSize
        let margin: CGFloat = 20
        let visible = screen.visibleFrame
        let restFrame = CGRect(
            x: visible.maxX - size.width - margin, y: visible.minY + margin, width: size.width,
            height: size.height)

        let panel = PopupPanel(
            contentRect: restFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.contentView = content
        content.onDismiss = { [weak self] in self?.dismiss(animated: true) }
        self.panel = panel

        if Theme.Motion.reduced {
            panel.setFrame(restFrame, display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Theme.Motion.quickFade
                panel.animator().alphaValue = 1
            }
        } else {
            var start = restFrame
            start.origin.x += 44
            panel.setFrame(start, display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.38
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.15, 0.3, 1)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(restFrame, display: true)
            }
        }
        content.startTimer()
    }

    private static func screenUnderPointer() -> NSScreen {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func announce(_ message: String) {
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

private final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var contentViewAsPopup: PopupContentView? { contentView as? PopupContentView }
}

private final class PopupContentView: NSView, NSDraggingSource {
    enum Kind {
        case success(url: URL, pixelSize: CGSize)
        case failure
    }

    var onActivate: (() -> Void)?
    var onDismiss: (() -> Void)?

    private let kind: Kind
    private var linger: PopupLingerPolicy
    private var timer: Timer?
    private let closeButton = NSButton()
    private var mouseDownPoint: CGPoint?
    private var dragStarted = false
    private let fileURL: URL?
    private var dragImage: NSImage?

    private static let width: CGFloat = 300
    private static let padding: CGFloat = 12

    init(
        kind: Kind, title: String, detail: String, hint: String, accessibilityText: String,
        dismissLabel: String,
        linger: PopupLingerPolicy
    ) {
        self.kind = kind
        self.linger = linger
        if case .success(let url, _) = kind { fileURL = url } else { fileURL = nil }
        super.init(frame: .zero)
        wantsLayer = true
        buildBackground()
        buildContent(title: title, detail: detail, hint: hint, dismissLabel: dismissLabel)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(accessibilityText)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Layout

    private func buildBackground() {
        layer?.cornerRadius = Theme.Radius.large
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = Theme.Palette.hairline.withAlphaComponent(0.55).cgColor
        if Theme.Motion.solidSurfaces {
            layer?.backgroundColor = Theme.Palette.surface.cgColor
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.translatesAutoresizingMaskIntoConstraints = false
            addSubview(effect)
            NSLayoutConstraint.activate([
                effect.leadingAnchor.constraint(equalTo: leadingAnchor),
                effect.trailingAnchor.constraint(equalTo: trailingAnchor),
                effect.topAnchor.constraint(equalTo: topAnchor),
                effect.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }
    }

    private func buildContent(title: String, detail: String, hint: String, dismissLabel: String) {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Theme.Spacing.s
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        if case .success(let url, let pixelSize) = kind {
            let thumbnail = NSImageView()
            thumbnail.image = NSImage(contentsOf: url)
            thumbnail.animates = true
            thumbnail.imageScaling = .scaleProportionallyUpOrDown
            thumbnail.wantsLayer = true
            thumbnail.layer?.cornerRadius = Theme.Radius.small
            thumbnail.layer?.masksToBounds = true
            thumbnail.layer?.backgroundColor = Theme.Palette.surfaceRaised.cgColor
            thumbnail.setAccessibilityElement(false)
            thumbnail.translatesAutoresizingMaskIntoConstraints = false
            let contentWidth = Self.width - Self.padding * 2
            let aspect = max(pixelSize.height, 1) / max(pixelSize.width, 1)
            let height = min(max(contentWidth * aspect, 90), 190)
            NSLayoutConstraint.activate([
                thumbnail.widthAnchor.constraint(equalToConstant: contentWidth),
                thumbnail.heightAnchor.constraint(equalToConstant: height),
            ])
            stack.addArrangedSubview(thumbnail)
            dragImage = thumbnail.image
        }

        let icon = NSImageView()
        let symbolName: String
        let tint: NSColor
        switch kind {
        case .success: (symbolName, tint) = ("checkmark.circle.fill", Theme.Palette.accent)
        case .failure: (symbolName, tint) = ("exclamationmark.triangle.fill", Theme.Palette.recording)
        }
        icon.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        icon.contentTintColor = tint
        icon.setAccessibilityElement(false)
        icon.setContentHuggingPriority(.required, for: .horizontal)

        let titleLabel = Self.label(
            title, font: .systemFont(ofSize: 14, weight: .semibold), color: Theme.Palette.textPrimary)
        let titleRow = NSStackView(views: [icon, titleLabel])
        titleRow.spacing = Theme.Spacing.xs + 2
        stack.addArrangedSubview(titleRow)

        let detailLabel = Self.label(
            detail, font: .systemFont(ofSize: 12), color: Theme.Palette.textSecondary)
        detailLabel.maximumNumberOfLines = 4
        detailLabel.preferredMaxLayoutWidth = Self.width - Self.padding * 2
        stack.addArrangedSubview(detailLabel)

        if !hint.isEmpty {
            stack.addArrangedSubview(
                Self.label(hint, font: .systemFont(ofSize: 11), color: Theme.Palette.textSecondary))
        }

        closeButton.bezelStyle = .circular
        closeButton.isBordered = false
        closeButton.image = NSImage(
            systemSymbolName: "xmark.circle.fill", accessibilityDescription: dismissLabel)
        closeButton.contentTintColor = Theme.Palette.textSecondary
        closeButton.target = self
        closeButton.action = #selector(closePressed)
        closeButton.alphaValue = 0
        closeButton.setAccessibilityLabel(dismissLabel)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(closeButton)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.width),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.padding),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.padding),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.padding),
            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            closeButton.widthAnchor.constraint(equalToConstant: 24),
            closeButton.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    private static func label(_ text: String, font: NSFont, color: NSColor) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = font
        field.textColor = color
        field.isSelectable = false
        field.setAccessibilityElement(false)
        return field
    }

    // MARK: Timer and hover

    func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        if linger.advance(by: 0.1) { onDismiss?() }
    }

    override func mouseEntered(with event: NSEvent) {
        linger.pointerEntered()
        window?.makeKey()
        animateCloseButton(visible: true)
    }

    override func mouseExited(with event: NSEvent) {
        linger.pointerExited()
        animateCloseButton(visible: false)
    }

    private func animateCloseButton(visible: Bool) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Theme.Motion.quickFade
            closeButton.animator().alphaValue = visible ? 1 : 0
        }
    }

    @objc private func closePressed() {
        onDismiss?()
    }

    // MARK: Click, drag, keys

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        dragStarted = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin = mouseDownPoint, let fileURL, !dragStarted else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - origin.x, point.y - origin.y) > 5 else { return }
        dragStarted = true
        let item = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
        let size = CGSize(width: 120, height: 80)
        item.setDraggingFrame(
            CGRect(origin: CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2), size: size),
            contents: dragImage)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownPoint = nil }
        guard !dragStarted else { return }
        onActivate?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onDismiss?() } else { super.keyDown(with: event) }
    }

    override func accessibilityPerformPress() -> Bool {
        onActivate?()
        return true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        .copy
    }
}
