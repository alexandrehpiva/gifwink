import CoreGraphics
import Foundation

/// A display as the UI sees it: AppKit global coordinates (origin at the bottom-left of the primary display).
public struct DisplayInfo: Sendable, Equatable {
    public var id: UInt32
    public var frame: CGRect
    public var backingScale: CGFloat

    public init(id: UInt32, frame: CGRect, backingScale: CGFloat) {
        self.id = id
        self.frame = frame
        self.backingScale = backingScale
    }
}

/// Converts a rectangle chosen on screen into what ScreenCaptureKit needs.
///
/// AppKit measures from the bottom-left of the primary display; ScreenCaptureKit's `sourceRect` is in points
/// from the top-left of the chosen display. Mixing the two up silently captures the wrong area.
public enum ScreenGeometry {
    public static let minimumOutputSide = 8

    /// The display holding most of `selection`, or `nil` if it overlaps none.
    public static func display(for selection: CGRect, in displays: [DisplayInfo]) -> DisplayInfo? {
        var best: DisplayInfo?
        var bestArea: CGFloat = 0
        for display in displays {
            let overlap = display.frame.intersection(selection)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > bestArea {
                best = display
                bestArea = area
            }
        }
        return best
    }

    /// Selection rectangle in the display's own top-left coordinates, clamped to the display.
    public static func sourceRect(for selection: CGRect, on display: DisplayInfo) -> CGRect {
        let clamped = selection.intersection(display.frame)
        guard !clamped.isNull else { return .zero }
        return CGRect(
            x: clamped.minX - display.frame.minX,
            y: display.frame.maxY - clamped.maxY,
            width: clamped.width,
            height: clamped.height)
    }

    /// Output pixel size: the region in points scaled by `scalePercent` (not by the Retina factor,
    /// which would make GIFs four times larger for no gain).
    public static func outputSize(for sourceRect: CGRect, scalePercent: Int) -> (width: Int, height: Int) {
        let factor = CGFloat(scalePercent) / 100
        let width = max(Int((sourceRect.width * factor).rounded()), minimumOutputSide)
        let height = max(Int((sourceRect.height * factor).rounded()), minimumOutputSide)
        return (width, height)
    }

    public static func configuration(
        selection: CGRect,
        displays: [DisplayInfo],
        framesPerSecond: Int,
        scalePercent: Int,
        showsCursor: Bool
    ) -> CaptureConfiguration? {
        guard let display = display(for: selection, in: displays) else { return nil }
        let source = sourceRect(for: selection, on: display)
        guard source.width >= 1, source.height >= 1 else { return nil }
        let size = outputSize(for: source, scalePercent: scalePercent)
        return CaptureConfiguration(
            displayID: display.id, sourceRect: source, outputWidth: size.width, outputHeight: size.height,
            framesPerSecond: framesPerSecond, showsCursor: showsCursor)
    }
}

/// The eight resize handles of a selection rectangle.
public enum SelectionHandle: CaseIterable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
}

/// Pure geometry for drawing, moving and resizing the capture rectangle (y axis points up).
public enum SelectionGeometry {
    public static let minimumSide: CGFloat = 32

    public static func normalizedRect(from start: CGPoint, to end: CGPoint, within bounds: CGRect) -> CGRect {
        let clampedStart = clamp(start, to: bounds)
        let clampedEnd = clamp(end, to: bounds)
        return CGRect(
            x: min(clampedStart.x, clampedEnd.x), y: min(clampedStart.y, clampedEnd.y),
            width: abs(clampedStart.x - clampedEnd.x), height: abs(clampedStart.y - clampedEnd.y))
    }

    public static func handlePoint(_ handle: SelectionHandle, of rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .top: CGPoint(x: rect.midX, y: rect.maxY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.maxY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .bottom: CGPoint(x: rect.midX, y: rect.minY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    /// The handle under `point`, nearest first, or `nil`.
    public static func handle(at point: CGPoint, of rect: CGRect, tolerance: CGFloat) -> SelectionHandle? {
        var best: SelectionHandle?
        var bestDistance = tolerance
        for candidate in SelectionHandle.allCases {
            let anchor = handlePoint(candidate, of: rect)
            let distance = hypot(anchor.x - point.x, anchor.y - point.y)
            if distance <= bestDistance {
                best = candidate
                bestDistance = distance
            }
        }
        return best
    }

    public static func resized(
        _ rect: CGRect, dragging handle: SelectionHandle, to point: CGPoint, within bounds: CGRect
    ) -> CGRect {
        var minX = rect.minX
        var maxX = rect.maxX
        var minY = rect.minY
        var maxY = rect.maxY
        let target = clamp(point, to: bounds)
        switch handle {
        case .topLeft, .left, .bottomLeft: minX = min(target.x, maxX - minimumSide)
        case .topRight, .right, .bottomRight: maxX = max(target.x, minX + minimumSide)
        case .top, .bottom: break
        }
        switch handle {
        case .topLeft, .top, .topRight: maxY = max(target.y, minY + minimumSide)
        case .bottomLeft, .bottom, .bottomRight: minY = min(target.y, maxY - minimumSide)
        case .left, .right: break
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    public static func moved(_ rect: CGRect, by delta: CGSize, within bounds: CGRect) -> CGRect {
        var origin = CGPoint(x: rect.minX + delta.width, y: rect.minY + delta.height)
        origin.x = min(max(origin.x, bounds.minX), bounds.maxX - rect.width)
        origin.y = min(max(origin.y, bounds.minY), bounds.maxY - rect.height)
        return CGRect(origin: origin, size: rect.size)
    }

    private static func clamp(_ point: CGPoint, to bounds: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX), y: min(max(point.y, bounds.minY), bounds.maxY))
    }
}
