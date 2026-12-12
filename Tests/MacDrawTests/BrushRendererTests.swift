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

final class BrushVariantTests: XCTestCase {
    private func diagonal(down: Bool) -> [(CGFloat, CGFloat, CGFloat)] {
        stride(from: CGFloat(20), through: 80, by: 5).map { ($0, down ? $0 : 100 - $0, 1) }
    }

    private func render(_ s: Stroke) -> CGContext {
        let ctx = makeBitmap()
        BrushRenderer.render(s, in: ctx, finished: true)
        return ctx
    }

    private func pen(_ tip: PenTip, _ pts: [(CGFloat, CGFloat, CGFloat)], seed: UInt64 = 42) -> Stroke {
        let s = makeStroke(.pen, size: 8, seed: seed, points: pts)
        return Stroke.with(s, penTip: tip)
    }

    private func pencil(_ kind: PencilKind, _ pts: [(CGFloat, CGFloat, CGFloat)] = horizontalLine(),
                        size: CGFloat = 6, seed: UInt64 = 42) -> Stroke {
        Stroke.with(makeStroke(.pencil, size: size, seed: seed, points: pts), pencilKind: kind)
    }

    /// The ╱ nib runs up and to the right, so a stroke down and to the right crosses it: thick.
    func testCalligraphyIsThickAcrossTheNibAndThinAlongIt() {
        let across = paintedPixelCount(render(pen(.calligraphy, diagonal(down: true))))
        let along = paintedPixelCount(render(pen(.calligraphy, diagonal(down: false))))
        XCTAssertGreaterThan(across, along * 3)

        let mirrored = paintedPixelCount(render(pen(.calligraphyLeft, diagonal(down: false))))
        XCTAssertGreaterThan(mirrored, along * 3, "the ╲ nib is the other way round")
    }

    func testRoundTipIsTheSameWidthEveryWay() {
        let a = Double(paintedPixelCount(render(pen(.round, diagonal(down: true)))))
        let b = Double(paintedPixelCount(render(pen(.round, diagonal(down: false)))))
        XCTAssertEqual(a, b, accuracy: a * 0.1)
    }

    func testFlatNibMakesVerticalsThickerThanHorizontals() {
        let vertical = stride(from: CGFloat(20), through: 80, by: 5).map { (CGFloat(50), $0, CGFloat(1)) }
        let v = paintedPixelCount(render(pen(.flatNib, vertical)))
        let h = paintedPixelCount(render(pen(.flatNib, horizontalLine())))
        XCTAssertGreaterThan(v, h * 3)
    }

    func testNibDotPaints() {
        let ctx = render(pen(.calligraphy, [(50, 50, 1)]))
        XCTAssertGreaterThan(paintedPixelCount(ctx), 0)
    }

    func testEveryVariantDrawsLiveTheSameAsReplayed() {
        var strokes = PenTip.allCases.map { pen($0, horizontalLine()) }
        strokes += PencilKind.allCases.map { pencil($0) }
        for s in strokes {
            let pts = s.points
            let live = makeBitmap()
            let growing = Stroke(tool: s.tool, color: s.color, size: s.size, seed: s.seed,
                                 penTip: s.penTip, pencilKind: s.pencilKind)
            for (i, p) in pts.enumerated() {
                growing.points.append(p)
                BrushRenderer.renderSegment(growing, index: i, in: live)
            }
            BrushRenderer.renderEnd(growing, in: live)
            XCTAssertEqual(pixels(live), pixels(render(s)), "\(s.penTip.name) \(s.pencilKind.name)")
        }
    }

    func testEveryVariantStaysInsideItsDirtyRect() {
        let pts: [(CGFloat, CGFloat, CGFloat)] = [(20, 20, 1), (40, 30, 0.6), (60, 50, 1), (70, 75, 0.3)]
        var strokes = PenTip.allCases.map { Stroke.with(makeStroke(.pen, size: 12, points: pts), penTip: $0) }
        strokes += PencilKind.allCases.map { pencil($0, pts, size: 12) }
        for s in strokes {
            let ctx = makeBitmap()
            var dirty = CGRect.null
            for i in s.points.indices {
                dirty = dirty.union(BrushRenderer.renderSegment(s, index: i, in: ctx))
            }
            dirty = dirty.union(BrushRenderer.renderEnd(s, in: ctx))
            var outside = 0
            for y in 0..<100 {
                for x in 0..<100 where alpha(ctx, x: x, y: y) > 0 {
                    if !dirty.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)) { outside += 1 }
                }
            }
            XCTAssertEqual(outside, 0, "\(s.tool.name) \(s.penTip.name) \(s.pencilKind.name)")
        }
    }

    func testPencilMediaReplayIdenticallyAndDifferBySeed() {
        for kind in PencilKind.allCases {
            XCTAssertEqual(pixels(render(pencil(kind, seed: 7))), pixels(render(pencil(kind, seed: 7))), kind.name)
            XCTAssertNotEqual(pixels(render(pencil(kind, seed: 7))), pixels(render(pencil(kind, seed: 8))), kind.name)
        }
    }

    func testMediaLookDifferent() {
        let images = PencilKind.allCases.map { pixels(render(pencil($0))) }
        XCTAssertEqual(Set(images.map { $0.hashValue }).count, images.count)
    }

    private func totalAlpha(_ ctx: CGContext) -> Int {
        let px = pixels(ctx)
        return stride(from: 3, to: px.count, by: 4).reduce(0) { $0 + Int(px[$1]) }
    }

    func testCharcoalIsDarkerThanGraphite() {
        XCTAssertGreaterThan(totalAlpha(render(pencil(.charcoal))), totalAlpha(render(pencil(.graphite))) * 14 / 10)
    }

    /// Chalk skips the hollows of the paper; pastel covers them.
    func testChalkLeavesGapsWherePastelCovers() {
        func gaps(_ ctx: CGContext) -> Int {
            var n = 0
            for y in 47...53 {
                for x in 20...80 where alpha(ctx, x: x, y: y) == 0 { n += 1 }
            }
            return n
        }
        let chalk = gaps(render(pencil(.chalk, size: 10)))
        let pastel = gaps(render(pencil(.pastel, size: 10)))
        XCTAssertGreaterThan(chalk, 4)
        XCTAssertLessThan(pastel, chalk / 2)
    }

    func testPaperToothIsFixedToTheCanvas() {
        XCTAssertEqual(BrushRenderer.tooth(12.3, 45.6), BrushRenderer.tooth(12.3, 45.6))
        let samples = stride(from: CGFloat(0), to: 200, by: 1.3).map { BrushRenderer.tooth($0, $0 * 0.7) }
        XCTAssertTrue(samples.allSatisfy { $0 >= 0 && $0 <= 1 })
        XCTAssertGreaterThan(Set(samples).count, 50, "texture, not a flat value")
    }

    /// A see-through stroke is drawn live from its solid copy, which must keep the tip and medium.
    func testSolidCopyKeepsTheVariant() {
        let s = Stroke(tool: .pen, color: CGColor(gray: 0, alpha: 1), size: 8, seed: 1, opacity: 0.5,
                       penTip: .calligraphy, pencilKind: .chalk)
        XCTAssertEqual(s.solid.penTip, .calligraphy)
        XCTAssertEqual(s.solid.pencilKind, .chalk)
        XCTAssertEqual(s.solid.opacity, 1)
    }

    /// The see-through layer is clipped to the stroke's bounds, so the widest medium must fit.
    func testBoundsHoldTheWidestVariant() {
        for kind in PencilKind.allCases {
            let s = pencil(kind, size: 20)
            let ctx = makeBitmap()
            BrushRenderer.render(s, in: ctx, finished: true)
            for y in 0..<100 {
                for x in 0..<100 where alpha(ctx, x: x, y: y) > 0 {
                    XCTAssertTrue(s.bounds.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)), kind.name)
                }
            }
        }
    }

    func testVariantWidths() {
        let base = BrushRenderer.width(tool: .pencil, size: 10, pressure: 1)
        XCTAssertEqual(BrushRenderer.width(for: pencil(.graphite, size: 10), pressure: 1), base)
        XCTAssertGreaterThan(BrushRenderer.width(for: pencil(.pastel, size: 10), pressure: 1), base)
        XCTAssertEqual(BrushRenderer.width(for: makeStroke(.pen, size: 10, points: []), pressure: 1), 10)
    }
}

extension Stroke {
    /// A copy of `s` with a different pen tip or pencil medium.
    static func with(_ s: Stroke, penTip: PenTip? = nil, pencilKind: PencilKind? = nil) -> Stroke {
        let c = Stroke(tool: s.tool, color: s.color, size: s.size, seed: s.seed, opacity: s.opacity,
                       penTip: penTip ?? s.penTip, pencilKind: pencilKind ?? s.pencilKind)
        c.points = s.points
        return c
    }
}
