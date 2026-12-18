import Foundation

/// Decides when the result popup disappears: after a fixed time, but never while the pointer is on it,
/// and with a short grace period after the pointer leaves.
public struct PopupLingerPolicy: Sendable, Equatable {
    public let lingerSeconds: TimeInterval
    public let graceAfterHoverSeconds: TimeInterval
    public private(set) var remaining: TimeInterval
    public private(set) var isHovering = false

    public init(lingerSeconds: TimeInterval = 4, graceAfterHoverSeconds: TimeInterval = 1.5) {
        self.lingerSeconds = lingerSeconds
        self.graceAfterHoverSeconds = graceAfterHoverSeconds
        self.remaining = lingerSeconds
    }

    public mutating func pointerEntered() {
        isHovering = true
    }

    public mutating func pointerExited() {
        isHovering = false
        remaining = max(remaining, graceAfterHoverSeconds)
    }

    /// Advances the clock; returns `true` once the popup should be dismissed.
    public mutating func advance(by seconds: TimeInterval) -> Bool {
        guard !isHovering else { return false }
        remaining -= seconds
        return remaining <= 0
    }
}
