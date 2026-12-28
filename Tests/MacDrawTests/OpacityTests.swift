import XCTest
@testable import MacDraw

private let black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

/// See-through paint: laid down as one piece, so where it overlaps itself it doesn't darken.
final class OpacityRenderTests: XCTestCase {
    func testOnlyPaintingToolsUseOpacity() {
        XCTAssertEqual(Set(Tool.allCases.filter(\.usesOpacity)),
                       [.pen, .pencil, .spray, .fill, .line, .arrow, .ruler, .shape, .text])
    }

    func testStrokeThatCrossesItselfStaysEvenlySeeThrough() {
        let ctx = makeBitmap()
        // Across and back along the same line: drawn piece by piece this would build up.
        let there = stride(from: CGFloat(10), through: 90, by: 5).map { ($0, CGFloat(50), CGFloat(1)) }
        let s = makeStroke(.pen, size: 10, points: there + there.reversed())
        let half = Stroke(tool: .pen, color: black, size: 10, seed: 1, opacity: 0.5)
        half.points = s.points
        BrushRenderer.render(half, in: ctx, finished: true)
        XCTAssertEqual(Int(alpha(ctx, x: 50, y: 50)), 128, accuracy: 2)
        XCTAssertEqual(Int(alpha(ctx, x: 20, y: 50)), 128, accuracy: 2)
    }

    func testSolidStrokeIsUnchanged() {
        let ctx = makeBitmap()
        BrushRenderer.render(makeStroke(.pen, size: 10, points: horizontalLine()), in: ctx, finished: true)
        XCTAssertEqual(alpha(ctx, x: 50, y: 50), 255)
    }

    func testSeeThroughFilledShapeDoesNotDarkenWhereOutlineMeetsFill() {
        let ctx = makeBitmap()
        let s = ShapeItem(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 80, y: 80), color: black,
                          width: 6, fillStyle: .filled, arrowHeads: .end, opacity: 0.25)
        ShapeRenderer.render(s, in: ctx)
        XCTAssertEqual(Int(alpha(ctx, x: 50, y: 50)), 64, accuracy: 2, "middle")
        XCTAssertEqual(Int(alpha(ctx, x: 21, y: 50)), 64, accuracy: 2, "edge, where outline and fill overlap")
    }

    func testStrokeBoundsHoldTheWholeStroke() {
        let s = makeStroke(.spray, size: 20, points: [(30, 40, 1), (60, 70, 1)])
        XCTAssertTrue(s.bounds.contains(CGRect(x: 20, y: 30, width: 50, height: 50)))
        XCTAssertTrue(makeStroke(.pen, points: []).bounds.isNull)
    }
}

/// Opacity through the canvas, driven with mouse and key events.
final class OpacityCanvasTests: XCTestCase {
    private var canvas: CanvasView!
    private var scale: CGFloat = 1

    override func setUp() {
        canvas = CanvasView(frame: NSRect(x: 0, y: 0, width: 200, height: 150))
        canvas.color = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        scale = CGFloat(canvas.flattenedImage()!.width) / 200
    }

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: canvas.convert(NSPoint(x: x, y: y), to: nil),
                           modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func path(_ points: [(CGFloat, CGFloat)]) {
        canvas.mouseDown(with: mouse(.leftMouseDown, points[0].0, points[0].1))
        for p in points.dropFirst() { canvas.mouseDragged(with: mouse(.leftMouseDragged, p.0, p.1)) }
        canvas.mouseUp(with: mouse(.leftMouseUp, points.last!.0, points.last!.1))
    }

    private func click(_ x: CGFloat, _ y: CGFloat) { path([(x, y)]) }

    private func press(_ chars: String) {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                 context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                 isARepeat: false, keyCode: 0)!
        canvas.keyDown(with: e)
    }

    /// Exported red channel at a point: 0 is black, 255 is white.
    private func red(at x: CGFloat, _ y: CGFloat) -> Int {
        let img = canvas.flattenedImage()!
        let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8,
                            bytesPerRow: img.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return Int(pixels(ctx)[Int(y * scale) * ctx.bytesPerRow + Int(x * scale) * 4])
    }

    func testDigitKeysSetOpacity() {
        press("5")
        XCTAssertEqual(canvas.opacity, 0.5)
        press("1")
        XCTAssertEqual(canvas.opacity, 0.1, accuracy: 0.0001)
        press("0")
        XCTAssertEqual(canvas.opacity, 1)
    }

    func testOpacityIsClamped() {
        canvas.opacity = 0
        XCTAssertEqual(canvas.opacity, CanvasView.opacityRange.lowerBound)
        canvas.opacity = 3
        XCTAssertEqual(canvas.opacity, 1)
    }

    func testLiveSeeThroughStrokeDoesNotBuildUpAndReplaysTheSame() {
        canvas.tool = .pen
        canvas.currentSize = 10
        canvas.opacity = 0.5
        let there = stride(from: CGFloat(20), through: 180, by: 4).map { ($0, CGFloat(75)) }
        path(there + there.reversed())
        XCTAssertEqual(red(at: 100, 75), 127, accuracy: 3, "half grey, not darker where it doubles back")

        canvas.undo()
        XCTAssertEqual(red(at: 100, 75), 255)
        canvas.redo() // rebuilt from the item list
        XCTAssertEqual(red(at: 100, 75), 127, accuracy: 3)
    }

    func testSeeThroughStrokesStackOnEachOther() {
        canvas.tool = .pen
        canvas.currentSize = 10
        canvas.opacity = 0.5
        path([(20, 75), (100, 75), (180, 75)])
        path([(20, 75), (100, 75), (180, 75)])
        XCTAssertEqual(red(at: 100, 75), 64, accuracy: 3, "two separate strokes do build up")
    }

    func testSeeThroughFill() {
        canvas.tool = .fill
        canvas.opacity = 0.5
        click(100, 75)
        XCTAssertEqual(red(at: 100, 75), 127, accuracy: 3)
    }

    func testSeeThroughLine() {
        canvas.tool = .line
        canvas.currentSize = 8
        canvas.opacity = 0.5
        path([(20, 75), (100, 75), (180, 75)])
        XCTAssertEqual(red(at: 100, 75), 127, accuracy: 3)
    }

    func testEraserIgnoresOpacity() {
        canvas.tool = .pen
        canvas.currentSize = 10
        path([(20, 75), (100, 75), (180, 75)])
        canvas.tool = .eraser
        canvas.currentSize = 40
        canvas.opacity = 0.3
        path([(20, 75), (100, 75), (180, 75)])
        XCTAssertEqual(red(at: 100, 75), 255, "erased completely")
    }
}
