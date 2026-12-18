import CoreGraphics

/// Where the floating recording controls sit relative to the capture rectangle.
public enum HUDPlacement {
    public static let gap: CGFloat = 12

    /// Below the rectangle when it fits, otherwise above, otherwise inside along the bottom edge.
    /// All rectangles use AppKit coordinates (y points up); `visibleFrame` is the usable screen area.
    public static func frame(hudSize: CGSize, selection: CGRect, visibleFrame: CGRect) -> CGRect {
        var x = selection.midX - hudSize.width / 2
        x = min(max(x, visibleFrame.minX + gap), visibleFrame.maxX - hudSize.width - gap)

        let below = selection.minY - gap - hudSize.height
        if below >= visibleFrame.minY + gap {
            return CGRect(x: x, y: below, width: hudSize.width, height: hudSize.height)
        }
        let above = selection.maxY + gap
        if above + hudSize.height <= visibleFrame.maxY - gap {
            return CGRect(x: x, y: above, width: hudSize.width, height: hudSize.height)
        }
        let inside = max(selection.minY + gap, visibleFrame.minY + gap)
        return CGRect(x: x, y: inside, width: hudSize.width, height: hudSize.height)
    }
}
