import XCTest
@testable import MacDraw

private let black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

private func stroke(_ tool: Tool, size: CGFloat = 10, opacity: CGFloat = 1, flow: CGFloat = 1,
                    penTip: PenTip = .round, pencilKind: PencilKind = .graphite,
                    points: [(CGFloat, CGFloat, CGFloat)]) -> Stroke {
    let s = Stroke(tool: tool, color: black, size: size, seed: 7, opacity: opacity, flow: flow,
                   penTip: penTip, pencilKind: pencilKind)
    s.points = points.map { StrokePoint(location: CGPoint(x: $0.0, y: $0.1), pressure: $0.2) }
    return s
}

private func totalAlpha(_ ctx: CGContext) -> Int {
    let px = pixels(ctx)
    return stride(from: 3, to: px.count, by: 4).reduce(0) { $0 + Int(px[$1]) }
}

private func rendered(_ s: Stroke) -> CGContext {
    let ctx = makeBitmap()
    BrushRenderer.render(s, in: ctx, finished: true)
    return ctx
}

/// Flow: how much paint one pass lays down. Below 1, paint builds up within a stroke, up to its opacity.
final class FlowRenderTests: XCTestCase {
    private let there = horizontalLine()
    private var thereAndBack: [(CGFloat, CGFloat, CGFloat)] { there + there.reversed() }

    func testOnlyFreehandPaintingToolsUseFlow() {
        XCTAssertEqual(Set(Tool.allCases.filter(\.usesFlow)), [.pen, .pencil, .spray])
    }

    func testDabAlphaCompoundsToTheFlow() {
        let a = BrushRenderer.dabAlpha(flow: 0.5, spacing: 1, thickness: 10)
        XCTAssertEqual(1 - pow(1 - a, 10), 0.5, accuracy: 0.0001)
        XCTAssertEqual(BrushRenderer.dabAlpha(flow: 1, spacing: 1, thickness: 10), 1)
    }

    func testOnePassComesToTheFlow() {
        let ctx = rendered(stroke(.pen, flow: 0.5, points: there))
        XCTAssertEqual(Int(alpha(ctx, x: 50, y: 50)), 128, accuracy: 10)
    }

    func testGoingBackOverBuildsUp() {
        let ctx = rendered(stroke(.pen, flow: 0.5, points: thereAndBack))
        XCTAssertEqual(Int(alpha(ctx, x: 50, y: 50)), 191, accuracy: 12)
    }

    func testFullFlowIsUnchanged() {
        let old = makeStroke(.pen, size: 10, points: thereAndBack)
        let full = stroke(.pen, flow: 1, points: thereAndBack)
        full.points = old.points
        XCTAssertEqual(pixels(rendered(full)), pixels(rendered(old)))
    }

    func testOpacityCapsTheBuildUp() {
        let scrub = Array(repeating: thereAndBack, count: 4).flatMap { $0 }
        let ctx = rendered(stroke(.pen, opacity: 0.5, flow: 0.5, points: scrub))
        XCTAssertEqual(Int(alpha(ctx, x: 50, y: 50)), 128, accuracy: 6)
    }

    func testTapComesToTheFlow() {
        let ctx = rendered(stroke(.pen, size: 20, flow: 0.5, points: [(50, 50, 1)]))
        XCTAssertEqual(Int(alpha(ctx, x: 50, y: 50)), 128, accuracy: 6)
    }

    func testNibWithFlowIsSeeThroughAndBuildsUp() {
        let once = alpha(rendered(stroke(.pen, flow: 0.4, penTip: .flatNib,
                                         points: [(50, 10, 1), (50, 30, 1), (50, 50, 1), (50, 70, 1), (50, 90, 1)])),
                         x: 50, y: 50)
        XCTAssertGreaterThan(once, 40)
        XCTAssertLessThan(once, 200)
        let down = [(CGFloat(50), CGFloat(10), CGFloat(1)), (50, 30, 1), (50, 50, 1), (50, 70, 1), (50, 90, 1)]
        let twice = alpha(rendered(stroke(.pen, flow: 0.4, penTip: .flatNib, points: down + down.reversed())),
                          x: 50, y: 50)
        XCTAssertGreaterThan(twice, once)
    }

    func testSprayAndPencilLayDownLessPaint() {
        for (tool, kind) in [(Tool.spray, PencilKind.graphite), (.pencil, .graphite), (.pencil, .charcoal),
                             (.pencil, .chalk), (.pencil, .pastel)] {
            let full = totalAlpha(rendered(stroke(tool, size: 20, pencilKind: kind, points: there)))
            let half = totalAlpha(rendered(stroke(tool, size: 20, flow: 0.5, pencilKind: kind, points: there)))
            XCTAssertLessThan(half, full * 9 / 10, "\(tool.name) \(kind.name)")
            XCTAssertGreaterThan(half, 0)
        }
    }

    func testSolidCopyKeepsTheFlow() {
        let s = stroke(.pen, opacity: 0.5, flow: 0.3, points: there)
        XCTAssertEqual(s.solid.flow, 0.3)
        XCTAssertEqual(s.solid.opacity, 1)
        XCTAssertTrue(s.needsLayer)
        XCTAssertTrue(s.solid.needsLayer)
        XCTAssertFalse(stroke(.pen, points: there).needsLayer)
    }

    func testReadout() {
        XCTAssertEqual(TopBar.strengthReadout(opacity: 0.3, flow: 1), "30%")
        XCTAssertEqual(TopBar.strengthReadout(opacity: 1, flow: 0.5), "100% · 50%")
    }
}

/// Flow through the canvas, driven with mouse and key events.
final class FlowCanvasTests: XCTestCase {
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

    private func press(_ chars: String, keyCode: UInt16, shift: Bool) {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [],
                                 timestamp: 0, windowNumber: 0, context: nil, characters: chars,
                                 charactersIgnoringModifiers: chars, isARepeat: false, keyCode: keyCode)!
        canvas.keyDown(with: e)
    }

    private func red(at x: CGFloat, _ y: CGFloat) -> Int {
        let img = canvas.flattenedImage()!
        let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8,
                            bytesPerRow: img.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return Int(pixels(ctx)[Int(y * scale) * ctx.bytesPerRow + Int(x * scale) * 4])
    }

    func testShiftDigitKeysSetFlowNotOpacity() {
        press("%", keyCode: 23, shift: true) // ⇧5
        XCTAssertEqual(canvas.flow, 0.5)
        XCTAssertEqual(canvas.opacity, 1)
        press("!", keyCode: 18, shift: true) // ⇧1
        XCTAssertEqual(canvas.flow, 0.1, accuracy: 0.0001)
        press(")", keyCode: 29, shift: true) // ⇧0
        XCTAssertEqual(canvas.flow, 1)
        press("3", keyCode: 20, shift: false)
        XCTAssertEqual(canvas.opacity, 0.3, accuracy: 0.0001)
        XCTAssertEqual(canvas.flow, 1)
    }

    func testFlowIsClamped() {
        canvas.flow = 0
        XCTAssertEqual(canvas.flow, CanvasView.flowRange.lowerBound)
        canvas.flow = 2
        XCTAssertEqual(canvas.flow, 1)
    }

    func testLiveStrokeBuildsUpAndReplaysTheSame() {
        canvas.tool = .pen
        canvas.currentSize = 10
        canvas.flow = 0.5
        let there = stride(from: CGFloat(20), through: 180, by: 4).map { ($0, CGFloat(75)) }
        path(there)
        let once = red(at: 100, 75)
        XCTAssertEqual(once, 127, accuracy: 12, "one pass comes to about half")

        canvas.undo()
        path(there + there.reversed())
        let twice = red(at: 100, 75)
        XCTAssertLessThan(twice, once - 30, "going back over it builds up")

        canvas.undo()
        XCTAssertEqual(red(at: 100, 75), 255)
        canvas.redo() // rebuilt from the item list
        XCTAssertEqual(red(at: 100, 75), twice, accuracy: 3)
    }

    func testLinesIgnoreFlow() {
        canvas.tool = .line
        canvas.currentSize = 8
        canvas.flow = 0.2
        path([(20, 75), (100, 75), (180, 75)])
        XCTAssertEqual(red(at: 100, 75), 0)
    }

    func testEraserIgnoresFlow() {
        canvas.tool = .pen
        canvas.currentSize = 10
        path([(20, 75), (100, 75), (180, 75)])
        canvas.tool = .eraser
        canvas.currentSize = 40
        canvas.flow = 0.2
        path([(20, 75), (100, 75), (180, 75)])
        XCTAssertEqual(red(at: 100, 75), 255, "erased completely")
    }
}
