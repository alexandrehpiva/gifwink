import CoreGraphics
import Testing

@testable import GifwinkCore

@Suite("Screen geometry")
struct ScreenGeometryTests {
    // Primary display 1440x900 at (0,0); a second display 1920x1080 to its right, raised by 200 points.
    private let primary = DisplayInfo(
        id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900), backingScale: 2)
    private let secondary = DisplayInfo(
        id: 2, frame: CGRect(x: 1440, y: 200, width: 1920, height: 1080), backingScale: 1)

    @Test(
        "Given a selection near the bottom of the primary display, when converted, then y is measured from the top"
    )
    func flipsVerticalAxis() {
        let selection = CGRect(x: 100, y: 50, width: 400, height: 300)  // 50 points above the bottom edge
        let source = ScreenGeometry.sourceRect(for: selection, on: primary)
        #expect(source == CGRect(x: 100, y: 550, width: 400, height: 300))
    }

    @Test("Given a selection on the second display, when converted, then it is relative to that display")
    func relativeToSecondDisplay() {
        let selection = CGRect(x: 1540, y: 1000, width: 200, height: 100)  // top of the display is y = 1280
        let source = ScreenGeometry.sourceRect(for: selection, on: secondary)
        #expect(source == CGRect(x: 100, y: 180, width: 200, height: 100))
    }

    @Test(
        "Given a selection spanning two displays, when the display is chosen, then the one with more area wins"
    )
    func picksDisplayWithMostOverlap() {
        // 140 points on the primary display, 260 on the secondary one.
        let selection = CGRect(x: 1300, y: 300, width: 400, height: 200)
        #expect(ScreenGeometry.display(for: selection, in: [primary, secondary])?.id == 2)
    }

    @Test("Given a selection outside every display, when the display is chosen, then there is none")
    func noDisplay() {
        #expect(
            ScreenGeometry.display(for: CGRect(x: 9000, y: 9000, width: 50, height: 50), in: [primary]) == nil
        )
    }

    @Test("Given a selection that sticks out of the display, when converted, then it is clamped")
    func clampsToDisplay() {
        let selection = CGRect(x: 1400, y: 800, width: 200, height: 200)
        let source = ScreenGeometry.sourceRect(for: selection, on: primary)
        #expect(source == CGRect(x: 1400, y: 0, width: 40, height: 100))
    }

    @Test(
        "Given a Retina display, when the output size is computed, then it follows points, not backing pixels"
    )
    func outputSizeUsesPoints() {
        let size = ScreenGeometry.outputSize(
            for: CGRect(x: 0, y: 0, width: 640, height: 480), scalePercent: 100)
        #expect(size.width == 640 && size.height == 480)
        let small = ScreenGeometry.outputSize(
            for: CGRect(x: 0, y: 0, width: 640, height: 480), scalePercent: 50)
        #expect(small.width == 320 && small.height == 240)
    }

    @Test("Given a full configuration request, when built, then it carries display, rect, size and fps")
    func buildsConfiguration() throws {
        let configuration = try #require(
            ScreenGeometry.configuration(
                selection: CGRect(x: 100, y: 50, width: 400, height: 300), displays: [primary, secondary],
                framesPerSecond: 20, scalePercent: 75, showsCursor: false))
        #expect(configuration.displayID == 1)
        #expect(configuration.sourceRect == CGRect(x: 100, y: 550, width: 400, height: 300))
        #expect(configuration.outputWidth == 300 && configuration.outputHeight == 225)
        #expect(configuration.framesPerSecond == 20)
        #expect(!configuration.showsCursor)
    }
}

@Suite("Selection geometry")
struct SelectionGeometryTests {
    private let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)

    @Test("Given a drag in any direction, when normalized, then width and height are positive")
    func normalizesDrag() {
        let rect = SelectionGeometry.normalizedRect(
            from: CGPoint(x: 300, y: 400), to: CGPoint(x: 100, y: 100), within: bounds)
        #expect(rect == CGRect(x: 100, y: 100, width: 200, height: 300))
    }

    @Test("Given a drag past the screen edge, when normalized, then it stops at the edge")
    func clampsDrag() {
        let rect = SelectionGeometry.normalizedRect(
            from: CGPoint(x: 900, y: 700), to: CGPoint(x: 2000, y: 2000), within: bounds)
        #expect(rect == CGRect(x: 900, y: 700, width: 100, height: 100))
    }

    @Test("Given a point near a corner, when the handle is looked up, then the corner handle is found")
    func findsHandle() {
        let rect = CGRect(x: 100, y: 100, width: 300, height: 200)
        #expect(SelectionGeometry.handle(at: CGPoint(x: 103, y: 298), of: rect, tolerance: 10) == .topLeft)
        #expect(SelectionGeometry.handle(at: CGPoint(x: 250, y: 100), of: rect, tolerance: 10) == .bottom)
        #expect(SelectionGeometry.handle(at: CGPoint(x: 250, y: 200), of: rect, tolerance: 10) == nil)
    }

    @Test(
        "Given the right edge is dragged left past the left edge, when resized, then the minimum side holds")
    func resizeKeepsMinimum() {
        let rect = CGRect(x: 100, y: 100, width: 300, height: 200)
        let resized = SelectionGeometry.resized(
            rect, dragging: .right, to: CGPoint(x: 50, y: 150), within: bounds)
        #expect(resized.width == SelectionGeometry.minimumSide)
        #expect(resized.minX == 100)
    }

    @Test("Given the top-left handle is dragged, when resized, then the opposite corner stays fixed")
    func resizeFromCorner() {
        let rect = CGRect(x: 100, y: 100, width: 300, height: 200)
        let resized = SelectionGeometry.resized(
            rect, dragging: .topLeft, to: CGPoint(x: 50, y: 350), within: bounds)
        #expect(resized == CGRect(x: 50, y: 100, width: 350, height: 250))
    }

    @Test("Given a move that would leave the screen, when moved, then the rectangle stays inside")
    func moveStaysInside() {
        let rect = CGRect(x: 100, y: 100, width: 300, height: 200)
        let moved = SelectionGeometry.moved(rect, by: CGSize(width: 5000, height: -5000), within: bounds)
        #expect(moved == CGRect(x: 700, y: 0, width: 300, height: 200))
    }
}

@Suite("HUD placement")
struct HUDPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 860)
    private let hud = CGSize(width: 300, height: 56)

    @Test("Given room below the selection, when placed, then the HUD sits under it, centered")
    func placesBelow() {
        let frame = HUDPlacement.frame(
            hudSize: hud, selection: CGRect(x: 500, y: 300, width: 400, height: 300), visibleFrame: screen)
        #expect(frame.maxY == 300 - HUDPlacement.gap)
        #expect(frame.midX == 700)
    }

    @Test("Given a selection at the bottom edge, when placed, then the HUD moves above it")
    func placesAbove() {
        let frame = HUDPlacement.frame(
            hudSize: hud, selection: CGRect(x: 500, y: 10, width: 400, height: 300), visibleFrame: screen)
        #expect(frame.minY == 310 + HUDPlacement.gap)
    }

    @Test("Given a full-height selection, when placed, then the HUD sits inside along the bottom")
    func placesInside() {
        let frame = HUDPlacement.frame(
            hudSize: hud, selection: CGRect(x: 100, y: 0, width: 1200, height: 860), visibleFrame: screen)
        #expect(frame.minY == HUDPlacement.gap)
        #expect(screen.contains(frame))
    }

    @Test("Given a selection near the left edge, when placed, then the HUD stays on screen")
    func clampsHorizontally() {
        let frame = HUDPlacement.frame(
            hudSize: hud, selection: CGRect(x: 0, y: 300, width: 60, height: 200), visibleFrame: screen)
        #expect(frame.minX >= HUDPlacement.gap)
    }
}
