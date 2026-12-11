import XCTest
@testable import MacDraw

private let black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

private func shape(_ kind: ShapeKind, from a: (CGFloat, CGFloat), to b: (CGFloat, CGFloat), width: CGFloat = 3,
                   fill: FillStyle = .outline, heads: ArrowHeads = .end) -> ShapeItem {
    ShapeItem(kind: kind, start: CGPoint(x: a.0, y: a.1), end: CGPoint(x: b.0, y: b.1), color: black,
              width: width, fillStyle: fill, arrowHeads: heads)
}

final class ShapeRendererTests: XCTestCase {
    func testPickableShapesLeaveOutLineAndArrow() {
        XCTAssertFalse(ShapeKind.pickable.contains(.line))
        XCTAssertFalse(ShapeKind.pickable.contains(.arrow))
        XCTAssertEqual(ShapeKind.pickable.count, ShapeKind.allCases.count - 2)
    }

    func testRectIsTheSameWhicheverWayYouDrag() {
        XCTAssertEqual(shape(.rectangle, from: (80, 70), to: (20, 10)).rect, CGRect(x: 20, y: 10, width: 60, height: 60))
    }

    func testOutlineLeavesTheMiddleEmpty() {
        let ctx = makeBitmap()
        ShapeRenderer.render(shape(.rectangle, from: (20, 20), to: (80, 80)), in: ctx)
        XCTAssertGreaterThan(alpha(ctx, x: 20, y: 50), 200, "left edge")
        XCTAssertEqual(alpha(ctx, x: 50, y: 50), 0, "middle")
    }

    func testFilledPaintsTheMiddle() {
        let ctx = makeBitmap()
        ShapeRenderer.render(shape(.ellipse, from: (20, 20), to: (80, 80), fill: .filled), in: ctx)
        XCTAssertEqual(alpha(ctx, x: 50, y: 50), 255)
        XCTAssertEqual(alpha(ctx, x: 21, y: 21), 0, "outside the ellipse's corner")
    }

    func testOutlineOnWhiteCoversWhatIsUnderneath() {
        let ctx = makeBitmap()
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        ShapeRenderer.render(shape(.diamond, from: (20, 20), to: (80, 80), fill: .outlineOnWhite), in: ctx)
        let px = pixels(ctx)
        let o = 50 * ctx.bytesPerRow + 50 * 4
        XCTAssertEqual(Array(px[o..<o + 4]), [255, 255, 255, 255], "white inside")
        let corner = 22 * ctx.bytesPerRow + 22 * 4
        XCTAssertEqual(px[corner], 255, "still red outside the diamond")
        XCTAssertEqual(px[corner + 1], 0)
    }

    func testEveryShapeStaysInsideItsBounds() {
        for kind in ShapeKind.allCases {
            for fill in FillStyle.allCases {
                let ctx = makeBitmap()
                let s = shape(kind, from: (30, 25), to: (70, 75), width: 4, fill: fill, heads: .both)
                let bounds = ShapeRenderer.render(s, in: ctx)
                XCTAssertGreaterThan(paintedPixelCount(ctx), 0, "\(kind.name) drew nothing")
                for y in 0..<100 {
                    for x in 0..<100 where alpha(ctx, x: x, y: y) > 0 {
                        XCTAssertTrue(bounds.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)),
                                      "\(kind.name): pixel (\(x), \(y)) outside \(bounds)")
                    }
                }
            }
        }
    }

    func testArrowheadIsWiderThanTheShaft() {
        let ctx = makeBitmap()
        ShapeRenderer.render(shape(.arrow, from: (10, 50), to: (90, 50), width: 2), in: ctx)
        func column(_ x: Int) -> Int { (0..<100).filter { alpha(ctx, x: x, y: $0) > 128 }.count }
        XCTAssertGreaterThan(column(82), column(40) * 2, "head near the end")
        XCTAssertLessThan(column(18), column(82), "no head at the start")
    }

    func testDoubleArrowHasHeadsAtBothEnds() {
        let ctx = makeBitmap()
        ShapeRenderer.render(shape(.arrow, from: (10, 50), to: (90, 50), width: 2, heads: .both), in: ctx)
        func column(_ x: Int) -> Int { (0..<100).filter { alpha(ctx, x: x, y: $0) > 128 }.count }
        XCTAssertGreaterThan(column(18), column(50) * 2)
        XCTAssertGreaterThan(column(82), column(50) * 2)
    }

    func testCylinderHasALineAcrossTheTop() {
        let r = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertNotNil(ShapeRenderer.paths(.cylinder, in: r).detail)
        XCTAssertNil(ShapeRenderer.paths(.rectangle, in: r).detail)
    }

    func testZeroSizeShapesDoNotCrash() {
        let ctx = makeBitmap()
        for kind in ShapeKind.allCases {
            ShapeRenderer.render(shape(kind, from: (50, 50), to: (50, 50)), in: ctx)
        }
    }
}

final class TextRendererTests: XCTestCase {
    func testTextDrawsBelowAndRightOfItsOrigin() {
        let ctx = makeBitmap()
        let t = TextItem(string: "W", style: TextStyle(family: "Helvetica", size: 40, bold: true, italic: false),
                         color: black, origin: CGPoint(x: 30, y: 30))
        let bounds = TextRenderer.render(t, in: ctx)
        XCTAssertGreaterThan(paintedPixelCount(ctx), 50)
        for y in 0..<100 {
            for x in 0..<100 where alpha(ctx, x: x, y: y) > 0 {
                XCTAssertGreaterThanOrEqual(x, 29)
                XCTAssertGreaterThanOrEqual(y, 29, "text must hang down from its origin in the y-down canvas")
                XCTAssertTrue(bounds.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)))
            }
        }
    }

    func testUnknownFontFallsBack() {
        let style = TextStyle(family: "No Such Font 123", size: 20, bold: true, italic: false)
        XCTAssertEqual(style.font.pointSize, 20)
    }
}

final class SprayTests: XCTestCase {
    func testSprayStaysInsideItsRadius() {
        let ctx = makeBitmap()
        BrushRenderer.render(makeStroke(.spray, size: 30, points: [(50, 50, 1)]), in: ctx, finished: true)
        XCTAssertGreaterThan(paintedPixelCount(ctx), 0)
        for y in 0..<100 {
            for x in 0..<100 where alpha(ctx, x: x, y: y) > 0 {
                XCTAssertLessThanOrEqual(hypot(CGFloat(x) + 0.5 - 50, CGFloat(y) + 0.5 - 50), 17.5)
            }
        }
    }

    func testSprayIsSpeckledNotSolid() {
        let ctx = makeBitmap()
        BrushRenderer.render(makeStroke(.spray, size: 30, points: [(50, 50, 1)]), in: ctx, finished: true)
        XCTAssertLessThan(paintedPixelCount(ctx), Int(CGFloat.pi * 15 * 15) / 2)
    }

    func testHoldingStillBuildsUpPaint() {
        let once = makeBitmap(), held = makeBitmap()
        BrushRenderer.render(makeStroke(.spray, size: 30, points: [(50, 50, 1)]), in: once, finished: true)
        BrushRenderer.render(makeStroke(.spray, size: 30, points: Array(repeating: (50, 50, 1), count: 20)),
                             in: held, finished: true)
        XCTAssertGreaterThan(paintedPixelCount(held), paintedPixelCount(once) * 3)
    }

    func testSprayReplayIsIdentical() {
        let a = makeBitmap(), b = makeBitmap(), c = makeBitmap()
        let pts = horizontalLine()
        BrushRenderer.render(makeStroke(.spray, size: 20, seed: 3, points: pts), in: a, finished: true)
        BrushRenderer.render(makeStroke(.spray, size: 20, seed: 3, points: pts), in: b, finished: true)
        BrushRenderer.render(makeStroke(.spray, size: 20, seed: 4, points: pts), in: c, finished: true)
        XCTAssertEqual(pixels(a), pixels(b))
        XCTAssertNotEqual(pixels(a), pixels(c))
    }

    func testSprayHasNoTail() {
        XCTAssertEqual(BrushRenderer.renderEnd(makeStroke(.spray, points: horizontalLine()), in: makeBitmap()), .null)
    }
}
