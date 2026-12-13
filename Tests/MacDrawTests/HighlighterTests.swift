import XCTest
@testable import MacDraw

/// The highlighter: a see-through flat tip that multiplies onto the drawing.
final class HighlighterRenderTests: XCTestCase {
    func testExistingToolsKeepTheirStoredNumbers() {
        let stored: [Tool] = [.pen, .pencil, .eraser, .spray, .fill, .eyedropper, .line, .arrow, .shape, .text,
                              .crop, .select]
        XCTAssertEqual(stored.map(\.rawValue), Array(0...11))
        XCTAssertEqual(Tool.highlighter.rawValue, 12)
    }

    func testHighlighterIsAFreehandToolWithAFixedStrength() {
        let h = Tool.highlighter
        XCTAssertEqual(h.shortcut, "h")
        XCTAssertTrue(h.isFreehand)
        XCTAssertTrue(h.usesThickness)
        XCTAssertFalse(h.usesOpacity)
        XCTAssertFalse(h.usesFlow)
        XCTAssertTrue(h.isRestorable)
        XCTAssertTrue(h.isReturnTarget)
    }

    private func highlight(_ points: [(CGFloat, CGFloat, CGFloat)], size: CGFloat = 20) -> Stroke {
        let s = Stroke(tool: .highlighter, color: CGColor(srgbRed: 1, green: 0.9, blue: 0, alpha: 1), size: size,
                       seed: 1, opacity: Tool.highlighterOpacity)
        s.points = points.map { StrokePoint(location: CGPoint(x: $0.0, y: $0.1), pressure: $0.2) }
        return s
    }

    func testStrokeThatGoesBackOverItselfDoesNotDarken() {
        let ctx = makeBitmap()
        let there = horizontalLine()
        BrushRenderer.render(highlight(there + there.reversed()), in: ctx, finished: true)
        XCTAssertEqual(Int(alpha(ctx, x: 50, y: 50)), 128, accuracy: 2)
        XCTAssertEqual(Int(alpha(ctx, x: 20, y: 50)), 128, accuracy: 2)
    }

    func testTipIsFlat() {
        let across = makeBitmap()
        BrushRenderer.render(highlight(horizontalLine()), in: across, finished: true)
        XCTAssertGreaterThan(alpha(across, x: 50, y: 58), 0, "full height across")
        XCTAssertEqual(alpha(across, x: 50, y: 62), 0)

        let down = makeBitmap()
        let vertical = stride(from: CGFloat(10), through: 90, by: 5).map { (CGFloat(50), $0, CGFloat(1)) }
        BrushRenderer.render(highlight(vertical), in: down, finished: true)
        XCTAssertGreaterThan(alpha(down, x: 50, y: 50), 0)
        XCTAssertEqual(alpha(down, x: 56, y: 50), 0, "narrow going down")
    }

    func testConvexHull() {
        let pts = [CGPoint(x: 0, y: 0), CGPoint(x: 2, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 2, y: 2),
                   CGPoint(x: 0, y: 2)]
        XCTAssertEqual(Set(BrushRenderer.convexHull(pts).map { "\($0.x),\($0.y)" }), ["0.0,0.0", "2.0,0.0", "2.0,2.0", "0.0,2.0"])
    }
}

/// Drives the canvas with the highlighter, the way a user would.
final class HighlighterCanvasTests: XCTestCase {
    private var canvas: CanvasView!
    private var scale: CGFloat = 1

    override func setUp() {
        canvas = CanvasView(frame: NSRect(x: 0, y: 0, width: 200, height: 150))
        canvas.color = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        scale = CGFloat(canvas.flattenedImage()!.width) / 200
    }

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat,
                       _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: canvas.convert(NSPoint(x: x, y: y), to: nil),
                           modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func drag(_ pts: [(CGFloat, CGFloat)], _ flags: NSEvent.ModifierFlags = []) {
        canvas.mouseDown(with: mouse(.leftMouseDown, pts[0].0, pts[0].1, flags))
        for p in pts.dropFirst() { canvas.mouseDragged(with: mouse(.leftMouseDragged, p.0, p.1, flags)) }
        canvas.mouseUp(with: mouse(.leftMouseUp, pts.last!.0, pts.last!.1, flags))
    }

    private func color(at x: CGFloat, _ y: CGFloat) -> [Int] {
        let img = canvas.flattenedImage()!
        let w = img.width, h = img.height
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = pixels(ctx)
        let o = Int(y * scale) * ctx.bytesPerRow + Int(x * scale) * 4
        return [Int(px[o]), Int(px[o + 1]), Int(px[o + 2])]
    }

    private func isWhite(_ c: [Int]) -> Bool { c.allSatisfy { $0 > 245 } }
    private func isDark(_ c: [Int]) -> Bool { c.allSatisfy { $0 < 60 } }
    private func isYellowish(_ c: [Int]) -> Bool { c[0] > 240 && c[1] > 200 && c[2] < 170 && c[2] > 80 }

    func testKeepsItsOwnColour() {
        canvas.tool = .highlighter
        XCTAssertEqual(canvas.color, Tool.highlighterYellow)
        canvas.color = .red
        canvas.tool = .pen
        XCTAssertEqual(canvas.color.usingColorSpace(.sRGB)?.redComponent, 0, "the pen is still black")
        canvas.tool = .highlighter
        XCTAssertEqual(canvas.color, .red)
        XCTAssertEqual(canvas.highlighterColor, .red)
    }

    func testEyeDropperPicksForTheHighlighter() {
        canvas.tool = .highlighter
        canvas.tool = .eyedropper
        drag([(30, 30)]) // a click on white paper
        XCTAssertEqual(canvas.tool, .highlighter)
        XCTAssertEqual(canvas.highlighterColor.usingColorSpace(.sRGB)?.blueComponent, 1, "picked white")
        XCTAssertEqual(canvas.inkColor.usingColorSpace(.sRGB)?.blueComponent, 0, "ink is still black")
    }

    func testTintsThePaperButLeavesInkDark() {
        canvas.tool = .pen
        canvas.sizes[.pen] = 6
        drag([(100, 20), (100, 75), (100, 130)])
        canvas.tool = .highlighter
        drag([(20, 75), (100, 75), (180, 75)])
        XCTAssertTrue(isYellowish(color(at: 50, 75)), "paper: \(color(at: 50, 75))")
        XCTAssertTrue(isDark(color(at: 100, 75)), "ink under it: \(color(at: 100, 75))")
        XCTAssertTrue(isDark(color(at: 100, 30)), "ink elsewhere")
        XCTAssertTrue(isWhite(color(at: 50, 120)), "paper elsewhere")
    }

    func testShiftDrawsAStraightLine() {
        canvas.tool = .highlighter
        drag([(20, 60), (70, 100), (120, 60)], .shift)
        XCTAssertTrue(isYellowish(color(at: 70, 60)), "on the line")
        XCTAssertTrue(isWhite(color(at: 70, 100)), "where the pen went")
    }

    func testWithoutShiftItFollowsThePen() {
        canvas.tool = .highlighter
        drag([(20, 60), (70, 100), (120, 60)])
        XCTAssertTrue(isWhite(color(at: 70, 60)))
    }

    func testUndoAndRedoLookTheSame() {
        canvas.tool = .highlighter
        drag([(20, 75), (100, 75), (180, 75)])
        let live = color(at: 60, 75)
        canvas.undo()
        XCTAssertTrue(isWhite(color(at: 60, 75)))
        canvas.redo()
        let replayed = color(at: 60, 75)
        for (a, b) in zip(live, replayed) { XCTAssertEqual(a, b, accuracy: 2) }
    }
}
