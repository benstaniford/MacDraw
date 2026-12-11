import XCTest
@testable import MacDraw

final class BrushWidthTests: XCTestCase {
    private let pressureBrushes: [Tool] = [.pen, .pencil, .eraser]

    func testWidthGrowsWithPressure() {
        for tool in pressureBrushes {
            let light = BrushRenderer.width(tool: tool, size: 10, pressure: 0.1)
            let hard = BrushRenderer.width(tool: tool, size: 10, pressure: 1)
            XCTAssertLessThan(light, hard, "\(tool.name)")
        }
    }

    func testFullPressureGivesFullSize() {
        for tool in pressureBrushes {
            XCTAssertEqual(BrushRenderer.width(tool: tool, size: 10, pressure: 1), 10, accuracy: 0.0001)
        }
    }

    func testPressureIsClamped() {
        for tool in pressureBrushes {
            XCTAssertEqual(BrushRenderer.width(tool: tool, size: 10, pressure: 5),
                           BrushRenderer.width(tool: tool, size: 10, pressure: 1))
            XCTAssertEqual(BrushRenderer.width(tool: tool, size: 10, pressure: -1),
                           BrushRenderer.width(tool: tool, size: 10, pressure: 0.02))
        }
    }

    func testSprayWidthIsItsSizeWhateverThePressure() {
        XCTAssertEqual(BrushRenderer.width(tool: .spray, size: 30, pressure: 0.1), 30)
        XCTAssertEqual(BrushRenderer.width(tool: .spray, size: 30, pressure: 1), 30)
    }

    func testTinyBrushHasMinimumWidth() {
        XCTAssertEqual(BrushRenderer.width(tool: .pen, size: 0.1, pressure: 0), 0.6)
        XCTAssertEqual(BrushRenderer.width(tool: .pencil, size: 0.1, pressure: 0), 0.5)
        XCTAssertEqual(BrushRenderer.width(tool: .eraser, size: 0.1, pressure: 0), 1)
    }
}

final class BrushRenderTests: XCTestCase {
    func testPenLinePaintsAlongItsPath() {
        let ctx = makeBitmap()
        BrushRenderer.render(makeStroke(.pen, points: horizontalLine()), in: ctx, finished: true)
        XCTAssertGreaterThan(alpha(ctx, x: 50, y: 50), 200)
        XCTAssertEqual(alpha(ctx, x: 50, y: 10), 0, "nothing far off the line")
    }

    func testSinglePointMakesADot() {
        let ctx = makeBitmap()
        BrushRenderer.render(makeStroke(.pen, size: 10, points: [(50, 50, 1)]), in: ctx, finished: true)
        XCTAssertGreaterThan(alpha(ctx, x: 50, y: 50), 200)
        XCTAssertEqual(alpha(ctx, x: 70, y: 50), 0)
    }

    func testHarderPressurePaintsMore() {
        let light = makeBitmap(), hard = makeBitmap()
        BrushRenderer.render(makeStroke(.pen, size: 10, points: horizontalLine(pressure: 0.1)), in: light, finished: true)
        BrushRenderer.render(makeStroke(.pen, size: 10, points: horizontalLine(pressure: 1)), in: hard, finished: true)
        XCTAssertLessThan(paintedPixelCount(light), paintedPixelCount(hard))
    }

    func testEraserClearsPaint() {
        let ctx = makeBitmap()
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        BrushRenderer.render(makeStroke(.eraser, size: 10, points: horizontalLine()), in: ctx, finished: true)
        XCTAssertEqual(alpha(ctx, x: 50, y: 50), 0, "erased on the line")
        XCTAssertEqual(alpha(ctx, x: 50, y: 10), 255, "untouched off the line")
    }

    func testPencilHasGrain() {
        let ctx = makeBitmap()
        BrushRenderer.render(makeStroke(.pencil, points: horizontalLine()), in: ctx, finished: true)
        XCTAssertGreaterThan(alpha(ctx, x: 50, y: 50), 0)
        let px = pixels(ctx)
        let levels = Set(stride(from: 3, to: px.count, by: 4).map { px[$0] })
        XCTAssertGreaterThan(levels.count, 20, "graphite should have many shades, not a flat line")
    }

    /// Undo and resize replay strokes, so pencil grain must come out identical every time.
    func testPencilReplayIsIdentical() {
        let a = makeBitmap(), b = makeBitmap(), c = makeBitmap()
        BrushRenderer.render(makeStroke(.pencil, seed: 7, points: horizontalLine()), in: a, finished: true)
        BrushRenderer.render(makeStroke(.pencil, seed: 7, points: horizontalLine()), in: b, finished: true)
        BrushRenderer.render(makeStroke(.pencil, seed: 8, points: horizontalLine()), in: c, finished: true)
        XCTAssertEqual(pixels(a), pixels(b))
        XCTAssertNotEqual(pixels(a), pixels(c))
    }

    /// Drawing a stroke piece by piece while the pen moves must match replaying it whole.
    func testLiveStrokeMatchesReplay() {
        for tool in [Tool.pen, .pencil] {
            let pts = horizontalLine()
            let live = makeBitmap()
            let growing = makeStroke(tool, points: [])
            for (i, p) in pts.enumerated() {
                growing.points.append(StrokePoint(location: CGPoint(x: p.0, y: p.1), pressure: p.2))
                BrushRenderer.renderSegment(growing, index: i, in: live)
            }
            BrushRenderer.renderEnd(growing, in: live)

            let replay = makeBitmap()
            BrushRenderer.render(makeStroke(tool, points: pts), in: replay, finished: true)
            XCTAssertEqual(pixels(live), pixels(replay), tool.name)
        }
    }

    func testSegmentDirtyRectCoversWhatWasDrawn() {
        let ctx = makeBitmap()
        let s = makeStroke(.pen, size: 8, points: [(20, 20, 1), (40, 30, 1), (60, 50, 1)])
        var dirty = CGRect.null
        for i in s.points.indices {
            dirty = dirty.union(BrushRenderer.renderSegment(s, index: i, in: ctx))
        }
        dirty = dirty.union(BrushRenderer.renderEnd(s, in: ctx))
        for y in 0..<100 {
            for x in 0..<100 where alpha(ctx, x: x, y: y) > 0 {
                XCTAssertTrue(dirty.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)),
                              "painted pixel (\(x), \(y)) outside dirty rect \(dirty)")
            }
        }
    }

    func testRenderEndNeedsTwoPoints() {
        let ctx = makeBitmap()
        XCTAssertEqual(BrushRenderer.renderEnd(makeStroke(.pen, points: [(10, 10, 1)]), in: ctx), .null)
        XCTAssertEqual(BrushRenderer.renderEnd(makeStroke(.pen, points: []), in: ctx), .null)
    }
}
