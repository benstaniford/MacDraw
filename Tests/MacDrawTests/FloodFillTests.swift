import XCTest
@testable import MacDraw

/// These use a bitmap with no CTM scale (1 pixel = 1 point), like the canvas at 1x.
final class FloodFillTests: XCTestCase {
    private let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    private let all = CGRect(x: 0, y: 0, width: 100, height: 100)

    /// A black box outline from (20, 20) to (80, 80).
    private func boxed() -> CGContext {
        let ctx = makeBitmap()
        ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        ctx.setLineWidth(2)
        ctx.stroke(CGRect(x: 20, y: 20, width: 60, height: 60))
        return ctx
    }

    private func fill(_ ctx: CGContext, x: Int, y: Int, tolerance: Int = 40, limit: CGRect? = nil) -> FillItem? {
        guard let m = FloodFill.mask(in: ctx, seedX: x, seedY: y, limit: limit ?? all, tolerance: tolerance) else {
            return nil
        }
        let item = FillItem(mask: m.image, rect: m.pixelRect, color: red)
        FloodFill.render(item, in: ctx)
        return item
    }

    private func rgb(_ ctx: CGContext, _ x: Int, _ y: Int) -> [UInt8] {
        let px = pixels(ctx)
        let o = y * ctx.bytesPerRow + x * 4
        return Array(px[o..<o + 3])
    }

    func testEmptyPixelsReadAsWhite() {
        let ctx = makeBitmap()
        let p = FloodFill.pixel(in: ctx, x: 5, y: 5)
        XCTAssertEqual(p?.r, 255)
        XCTAssertEqual(p?.g, 255)
        XCTAssertEqual(p?.b, 255)
        XCTAssertNil(FloodFill.pixel(in: ctx, x: 100, y: 0), "outside")
    }

    func testFillsInsideTheBoxOnly() throws {
        let ctx = boxed()
        let item = try XCTUnwrap(fill(ctx, x: 50, y: 50))
        XCTAssertEqual(rgb(ctx, 50, 50), [255, 0, 0])
        XCTAssertEqual(rgb(ctx, 25, 75), [255, 0, 0], "corner of the inside")
        XCTAssertEqual(alpha(ctx, x: 10, y: 10), 0, "outside stays empty")
        XCTAssertLessThanOrEqual(item.rect.maxX, 82)
        XCTAssertGreaterThanOrEqual(item.rect.minX, 18)
    }

    func testFillsOutsideAroundTheBox() {
        let ctx = boxed()
        _ = fill(ctx, x: 5, y: 5)
        XCTAssertEqual(rgb(ctx, 95, 95), [255, 0, 0])
        XCTAssertEqual(alpha(ctx, x: 50, y: 50), 0, "inside the box stays empty")
    }

    /// The mask is stored top row first; replay must not flip it upside down.
    func testReplayKeepsTheMaskUpright() throws {
        let ctx = makeBitmap()
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 30, width: 100, height: 2)) // wall across the top third
        let item = try XCTUnwrap(fill(ctx, x: 50, y: 10))

        let replay = makeBitmap()
        FloodFill.render(item, in: replay)
        XCTAssertGreaterThan(alpha(replay, x: 50, y: 10), 200, "top band filled")
        XCTAssertEqual(alpha(replay, x: 50, y: 70), 0, "bottom left alone")
    }

    func testToleranceDecidesWhatCountsAsTheSameColour() {
        let strict = makeBitmap(), loose = makeBitmap()
        for ctx in [strict, loose] {
            ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.9, blue: 0.9, alpha: 1))
            ctx.fill(CGRect(x: 50, y: 0, width: 50, height: 100)) // light grey right half
        }
        _ = fill(strict, x: 10, y: 50, tolerance: FillTolerance.low.value)
        _ = fill(loose, x: 10, y: 50, tolerance: FillTolerance.high.value)
        XCTAssertNotEqual(rgb(strict, 75, 50), [255, 0, 0], "low tolerance stops at the grey")
        XCTAssertEqual(rgb(loose, 75, 50), [255, 0, 0], "high tolerance runs into it")
    }

    func testFillStaysInsideTheLimit() {
        let ctx = makeBitmap()
        _ = fill(ctx, x: 10, y: 10, limit: CGRect(x: 0, y: 0, width: 40, height: 40))
        XCTAssertEqual(rgb(ctx, 30, 30), [255, 0, 0])
        XCTAssertEqual(alpha(ctx, x: 60, y: 60), 0)
    }

    func testSeedOutsideTheLimitDoesNothing() {
        XCTAssertNil(FloodFill.mask(in: makeBitmap(), seedX: 60, seedY: 60,
                                    limit: CGRect(x: 0, y: 0, width: 40, height: 40), tolerance: 40))
    }
}

final class ColorMathTests: XCTestCase {
    private func assertRGB(_ c: (CGFloat, CGFloat, CGFloat), _ r: CGFloat, _ g: CGFloat, _ b: CGFloat,
                           file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(c.0, r, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(c.1, g, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(c.2, b, accuracy: 0.001, file: file, line: line)
    }

    func testHSBPrimaries() {
        assertRGB(ColorMath.hsbToRGB(0, 1, 1), 1, 0, 0)
        assertRGB(ColorMath.hsbToRGB(1.0 / 3, 1, 1), 0, 1, 0)
        assertRGB(ColorMath.hsbToRGB(2.0 / 3, 1, 1), 0, 0, 1)
        assertRGB(ColorMath.hsbToRGB(1, 1, 1), 1, 0, 0) // hue wraps
        assertRGB(ColorMath.hsbToRGB(0.4, 0, 0.5), 0.5, 0.5, 0.5)
        assertRGB(ColorMath.hsbToRGB(0.7, 1, 0), 0, 0, 0)
    }

    func testHexRoundTrip() throws {
        let c = try XCTUnwrap(ColorMath.color(hex: "#1E5ED1"))
        XCTAssertEqual(ColorMath.hex(c), "#1E5ED1")
        XCTAssertEqual(ColorMath.color(hex: "fff").map(ColorMath.hex), "#FFFFFF")
        XCTAssertEqual(ColorMath.color(hex: " 00ff00 ").map(ColorMath.hex), "#00FF00")
    }

    func testBadHexIsRejected() {
        XCTAssertNil(ColorMath.color(hex: "#12345"))
        XCTAssertNil(ColorMath.color(hex: "zzzzzz"))
        XCTAssertNil(ColorMath.color(hex: ""))
    }
}
