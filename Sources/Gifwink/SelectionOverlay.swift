import AppKit
import GifwinkCore

/// Dims every screen and lets the user draw, move and resize the capture rectangle.
/// The rectangle lives in AppKit global coordinates and never spans two displays.
@MainActor
final class SelectionController {
    var onChange: ((CGRect?) -> Void)?
    var onConfirm: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private let model: AppModel
    private var windows: [SelectionWindow] = []
    private(set) var rect: CGRect? {
        didSet { redrawAll(); onChange?(rect) }
    }
    /// The display the rectangle was started on; moves and resizes stay inside it.
    private var activeScreenFrame: CGRect?

    init(model: AppModel) {
        self.model = model
    }

    var outputPixelSize: (width: Int, height: Int)? {
        guard let rect else { return nil }
        return ScreenGeometry.outputSize(
            for: rect, scalePercent: model.settings.effectiveOptions.scalePercent)
    }

    func show() {
        for screen in NSScreen.screens {
            let window = SelectionWindow(screen: screen)
            let view = SelectionView(controller: self, screen: screen)
            window.contentView = view
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(view)
            windows.append(window)
        }
        NSApp.activate(ignoringOtherApps: true)
        NSCursor.crosshair.set()
    }

    func hide() {
        // Detach the views first: a hidden window can still deliver tracking-area events, and the
        // views only hold an unowned reference to this controller.
        for window in windows {
            window.contentView = nil
            window.orderOut(nil)
            window.close()
        }
        windows.removeAll()
    }

    func confirm() {
        guard let rect, isUsable(rect) else { return }
        onConfirm?(rect)
    }

    func cancel() {
        onCancel?()
    }

    func isUsable(_ rect: CGRect) -> Bool {
        rect.width >= SelectionGeometry.minimumSide && rect.height >= SelectionGeometry.minimumSide
    }

    // MARK: Called by the views

    fileprivate func beginCreate(at point: CGPoint, on screenFrame: CGRect) {
        activeScreenFrame = screenFrame
    }

    fileprivate func updateCreate(from start: CGPoint, to point: CGPoint) {
        guard let bounds = activeScreenFrame else { return }
        rect = SelectionGeometry.normalizedRect(from: start, to: point, within: bounds)
    }

    fileprivate func resize(_ original: CGRect, handle: SelectionHandle, to point: CGPoint) {
        guard let bounds = activeScreenFrame else { return }
        rect = SelectionGeometry.resized(original, dragging: handle, to: point, within: bounds)
    }

    fileprivate func move(_ original: CGRect, by delta: CGSize) {
        guard let bounds = activeScreenFrame else { return }
        rect = SelectionGeometry.moved(original, by: delta, within: bounds)
    }

    fileprivate func nudge(by delta: CGSize) {
        guard let current = rect, let bounds = activeScreenFrame else { return }
        rect = SelectionGeometry.moved(current, by: delta, within: bounds)
    }

    fileprivate func finishDrag(previous: CGRect?) {
        guard let current = rect else { return }
        if !isUsable(current) { rect = previous }
    }

    fileprivate var currentRect: CGRect? { rect }
    fileprivate var activeFrame: CGRect? { activeScreenFrame }

    private func redrawAll() {
        for window in windows { window.contentView?.needsDisplay = true }
        let description = rect.map { model.text(.selectionAccessibility, Int($0.width), Int($0.height)) }
        for window in windows { window.contentView?.setAccessibilityLabel(description) }
    }

    fileprivate func text(_ key: L10nKey) -> String { model.text(key) }

    fileprivate func sizeLabel(for rect: CGRect) -> String {
        let size = ScreenGeometry.outputSize(
            for: rect, scalePercent: model.settings.effectiveOptions.scalePercent)
        return model.text(.hudDimensions, size.width, size.height)
    }
}

private final class SelectionWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class SelectionView: NSView {
    private unowned let controller: SelectionController
    private let screenFrame: CGRect

    private enum Drag {
        case create(start: CGPoint, previous: CGRect?)
        case move(original: CGRect, start: CGPoint)
        case resize(original: CGRect, handle: SelectionHandle)
    }
    private var drag: Drag?

    init(controller: SelectionController, screen: NSScreen) {
        self.controller = controller
        screenFrame = screen.frame
        super.init(frame: NSRect(origin: .zero, size: screen.frame.size))
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.activeAlways, .mouseMoved, .inVisibleRect, .cursorUpdate], owner: self
            ))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Coordinates

    private func globalPoint(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        return CGPoint(x: local.x + screenFrame.minX, y: local.y + screenFrame.minY)
    }

    private func localRect(_ rect: CGRect) -> CGRect {
        rect.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSBezierPath(rect: bounds)
        let selection = controller.currentRect.map(localRect)
        if let selection {
            dim.append(NSBezierPath(rect: selection))
            dim.windingRule = .evenOdd
        }
        Theme.Palette.selectionDim.setFill()
        dim.fill()

        guard let selection, controller.activeFrame == screenFrame else {
            if controller.currentRect == nil { drawHint() }
            return
        }
        drawBorder(selection)
        drawHandles(selection)
        drawSizeLabel(selection)
    }

    private func drawBorder(_ rect: CGRect) {
        let outer = NSBezierPath(rect: rect.insetBy(dx: -1, dy: -1))
        outer.lineWidth = 1
        NSColor.black.withAlphaComponent(0.45).setStroke()
        outer.stroke()
        let inner = NSBezierPath(rect: rect)
        inner.lineWidth = 1.5
        NSColor.white.setStroke()
        inner.stroke()
    }

    private func drawHandles(_ rect: CGRect) {
        for handle in SelectionHandle.allCases {
            let point = SelectionGeometry.handlePoint(handle, of: rect)
            let dot = NSBezierPath(ovalIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10))
            NSColor.white.setFill()
            dot.fill()
            NSColor.black.withAlphaComponent(0.55).setStroke()
            dot.lineWidth = 1
            dot.stroke()
        }
    }

    private func drawSizeLabel(_ rect: CGRect) {
        drawPill(text: controller.sizeLabel(for: controller.currentRect ?? .zero), near: rect)
    }

    private func drawHint() {
        guard NSMouseInRect(NSEvent.mouseLocation, screenFrame, false) else { return }
        drawPill(
            text: controller.text(.hudHint),
            at: CGPoint(x: bounds.midX, y: bounds.maxY - 120), centered: true)
    }

    private func drawPill(text: String, near rect: CGRect) {
        let attributes = Self.labelAttributes
        let size = (text as NSString).size(withAttributes: attributes)
        let pill = CGSize(width: size.width + 20, height: size.height + 10)
        var origin = CGPoint(x: rect.minX, y: rect.maxY + 8)
        if origin.y + pill.height > bounds.maxY { origin.y = rect.maxY - pill.height - 8 }
        drawPill(
            text: text, frame: CGRect(origin: origin, size: pill), attributes: attributes, textSize: size)
    }

    private func drawPill(text: String, at point: CGPoint, centered: Bool) {
        let attributes = Self.labelAttributes
        let size = (text as NSString).size(withAttributes: attributes)
        let pill = CGSize(width: size.width + 28, height: size.height + 14)
        let frame = CGRect(x: point.x - pill.width / 2, y: point.y, width: pill.width, height: pill.height)
        drawPill(text: text, frame: frame, attributes: attributes, textSize: size)
    }

    private func drawPill(
        text: String, frame: CGRect, attributes: [NSAttributedString.Key: Any], textSize: CGSize
    ) {
        let background = NSBezierPath(
            roundedRect: frame, xRadius: frame.height / 2, yRadius: frame.height / 2)
        NSColor.black.withAlphaComponent(0.78).setFill()
        background.fill()
        (text as NSString).draw(
            at: CGPoint(
                x: frame.minX + (frame.width - textSize.width) / 2,
                y: frame.minY + (frame.height - textSize.height) / 2),
            withAttributes: attributes)
    }

    private static var labelAttributes: [NSAttributedString.Key: Any] {
        [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let point = globalPoint(event)
        if let rect = controller.currentRect, controller.activeFrame == screenFrame {
            if let handle = SelectionGeometry.handle(at: point, of: rect, tolerance: 14) {
                drag = .resize(original: rect, handle: handle)
                return
            }
            if rect.contains(point) {
                drag = .move(original: rect, start: point)
                NSCursor.closedHand.set()
                return
            }
        }
        controller.beginCreate(at: point, on: screenFrame)
        drag = .create(start: point, previous: controller.currentRect)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = globalPoint(event)
        switch drag {
        case .create(let start, _):
            controller.updateCreate(from: start, to: point)
        case .move(let original, let start):
            controller.move(original, by: CGSize(width: point.x - start.x, height: point.y - start.y))
        case .resize(let original, let handle):
            controller.resize(original, handle: handle, to: point)
        case nil:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        if case .create(_, let previous) = drag { controller.finishDrag(previous: previous) }
        drag = nil
        updateCursor(at: globalPoint(event))
    }

    override func mouseMoved(with event: NSEvent) {
        updateCursor(at: globalPoint(event))
    }

    override func cursorUpdate(with event: NSEvent) {
        updateCursor(at: globalPoint(event))
    }

    private func updateCursor(at point: CGPoint) {
        guard let rect = controller.currentRect, controller.activeFrame == screenFrame else {
            NSCursor.crosshair.set()
            return
        }
        if let handle = SelectionGeometry.handle(at: point, of: rect, tolerance: 14) {
            Self.cursor(for: handle).set()
        } else if rect.contains(point) {
            NSCursor.openHand.set()
        } else {
            NSCursor.crosshair.set()
        }
    }

    private static func cursor(for handle: SelectionHandle) -> NSCursor {
        switch handle {
        case .left, .right: .resizeLeftRight
        case .top, .bottom: .resizeUpDown
        default: .crosshair
        }
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 36, 76: controller.confirm()
        case 53: controller.cancel()
        case 123: controller.nudge(by: CGSize(width: -step, height: 0))
        case 124: controller.nudge(by: CGSize(width: step, height: 0))
        case 125: controller.nudge(by: CGSize(width: 0, height: -step))
        case 126: controller.nudge(by: CGSize(width: 0, height: step))
        default: super.keyDown(with: event)
        }
    }
}
