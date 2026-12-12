import XCTest
@testable import MacDraw

/// Stroke smoothing: steadies wobbly tablet input point by point, keeping pressure.
final class SmoothingTests: XCTestCase {
    private func pt(_ x: CGFloat, _ y: CGFloat, _ pressure: CGFloat = 1) -> StrokePoint {
        StrokePoint(location: CGPoint(x: x, y: y), pressure: pressure)
    }

    /// A line along y = 50 with ±3 of zig-zag wobble.
    private var wobbly: [StrokePoint] {
        (0..<40).map { i in pt(CGFloat(i) * 3, 50 + (i % 2 == 0 ? 3 : -3)) }
    }

    /// Largest distance from y = 50, once the average has settled.
    private func wobble(_ level: Smoothing) -> CGFloat {
        var s = StrokeSmoother(level)
        let out = wobbly.map { s.add($0) }
        return out.dropFirst(20).map { abs($0.location.y - 50) }.max()!
    }

    func testRawValuesAreStable() {
        // Stored in user defaults.
        XCTAssertEqual(Smoothing.allCases.map(\.rawValue), [0, 1, 2, 3])
        XCTAssertEqual(Smoothing.allCases.map(\.name), ["Off", "Low", "Medium", "High"])
    }

    func testOffLeavesPointsAlone() {
        var s = StrokeSmoother(.off)
        for p in wobbly {
            XCTAssertEqual(s.add(p).location, p.location)
        }
        XCTAssertTrue(s.finish(to: pt(500, 500)).isEmpty)
    }

    func testHigherLevelsAreSteadier() {
        let off = wobble(.off), low = wobble(.low), medium = wobble(.medium), high = wobble(.high)
        XCTAssertEqual(off, 3, accuracy: 0.001)
        XCTAssertLessThan(low, off)
        XCTAssertLessThan(medium, low)
        XCTAssertLessThan(high, medium)
        XCTAssertLessThan(high, 1)
    }

    func testFirstPointIsWhereThePenTouchedDown() {
        var s = StrokeSmoother(.high)
        XCTAssertEqual(s.add(pt(10, 20)).location, CGPoint(x: 10, y: 20))
    }

    func testPressureIsKept() {
        var s = StrokeSmoother(.high)
        let pressures: [CGFloat] = [0.1, 0.9, 0.3, 0.7, 0.5]
        for (i, p) in pressures.enumerated() {
            XCTAssertEqual(s.add(pt(CGFloat(i) * 10, 0, p)).pressure, p)
        }
    }

    func testFinishCatchesUpWithThePen() throws {
        var s = StrokeSmoother(.high)
        _ = s.add(pt(0, 0))
        let lagging = s.add(pt(40, 0, 0.6))
        XCTAssertLessThan(lagging.location.x, 40, "smoothing trails the pen")

        let tail = s.finish(to: pt(40, 0, 0.6))
        let end = try XCTUnwrap(tail.last)
        XCTAssertEqual(end.location, CGPoint(x: 40, y: 0))
        XCTAssertEqual(end.pressure, 0.6)
        var prev = lagging.location
        for p in tail {
            XCTAssertLessThanOrEqual(hypot(p.location.x - prev.x, p.location.y - prev.y),
                                     StrokeSmoother.catchUpSpacing + 0.001)
            prev = p.location
        }
        XCTAssertTrue(s.finish(to: pt(40, 0)).isEmpty, "already caught up")
    }

    func testPreferencesWindowReportsTheLevel() {
        let prefs = PreferencesWindowController()
        var picked: Smoothing?
        prefs.onSmoothingChange = { picked = $0 }
        prefs.smoothingControl.selectedSegment = Smoothing.medium.rawValue
        prefs.smoothingChanged(nil)
        XCTAssertEqual(picked, .medium)
        prefs.smoothing = .high
        XCTAssertEqual(prefs.smoothingControl.selectedSegment, 3)
    }
}
