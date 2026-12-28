import XCTest
@testable import MacDraw

final class RulerFormatTests: XCTestCase {
    func testRoundsToThreeFigures() {
        XCTAssertEqual(RulerFormat.rounded(123.456), 123, accuracy: 1e-9)
        XCTAssertEqual(RulerFormat.rounded(0.0123456), 0.0123, accuracy: 1e-12)
        XCTAssertEqual(RulerFormat.rounded(98765), 98800, accuracy: 1e-6)
        XCTAssertEqual(RulerFormat.rounded(0), 0)
    }

    func testStringIsPlainDecimal() {
        XCTAssertEqual(RulerFormat.string(25), "25")
        XCTAssertEqual(RulerFormat.string(100), "100")
        XCTAssertEqual(RulerFormat.string(0.1 + 0.2), "0.3")
        XCTAssertEqual(RulerFormat.string(1234.5), "1234.5", "typed figures are kept")
        XCTAssertEqual(RulerFormat.string(0.00005), "0.00005")
        XCTAssertEqual(RulerFormat.string(25_000_000_000), "25000000000")
    }

    func testParse() {
        let uk = Locale(identifier: "en_GB"), german = Locale(identifier: "de_DE")
        XCTAssertEqual(RulerFormat.parse(" 12.5 ", locale: uk), 12.5)
        XCTAssertEqual(RulerFormat.parse("12,5", locale: german), 12.5)
        XCTAssertEqual(RulerFormat.parse("12.5", locale: german), 12.5)
        for bad in ["", "0", "-3", "abc", "1,200", "nan", "inf", "1e3", "1.2.3"] {
            XCTAssertNil(RulerFormat.parse(bad, locale: uk), bad)
        }
    }
}

final class RulerPromptTests: XCTestCase {
    func testUnitConvertsAnUntouchedSuggestion() throws {
        let p = RulerPromptController(metres: 0.25, unit: .cm, offersScale: true)
        XCTAssertEqual(p.field.stringValue, "25")
        p.setUnit(.mm)
        XCTAssertEqual(p.field.stringValue, "250")
        XCTAssertEqual(try XCTUnwrap(p.answer).metres, 0.25, accuracy: 1e-12)
    }

    func testUnitLeavesATypedNumberAlone() throws {
        let p = RulerPromptController(metres: 0.25, unit: .cm, offersScale: true)
        p.field.stringValue = "30"
        p.setUnit(.m)
        XCTAssertEqual(p.field.stringValue, "30")
        XCTAssertEqual(try XCTUnwrap(p.answer).metres, 30, accuracy: 1e-9)
    }

    func testFirstRulerStartsEmptyWithoutTheScaleBox() {
        let p = RulerPromptController(metres: nil, unit: .cm, offersScale: false)
        _ = p.view
        XCTAssertEqual(p.field.stringValue, "")
        XCTAssertNil(p.answer)
        XCTAssertTrue(p.scaleCheck.isHidden)
    }

    func testReturnAndEscape() {
        let p = RulerPromptController(metres: 1, unit: .m, offersScale: true)
        var done: [Bool] = []
        p.onDone = { done.append($0) }
        let editor = NSTextView()
        XCTAssertTrue(p.control(p.field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertTrue(p.control(p.field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        XCTAssertEqual(done, [true, false])
        p.field.stringValue = "abc"
        _ = p.control(p.field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(done, [true, false], "Return on nonsense keeps asking")
    }
}

final class RulerRendererTests: XCTestCase {
    private func ruler(_ a: CGPoint, _ b: CGPoint, metres: Double = 0.5, opacity: CGFloat = 1) -> RulerItem {
        RulerItem(start: a, end: b, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), width: 3,
                  opacity: opacity, metres: metres, unit: .cm)
    }

    func testToolSettings() {
        XCTAssertEqual(Tool.ruler.rawValue, 13)
        XCTAssertEqual(Set(Tool.allCases.map(\.shortcut)).count, Tool.allCases.count, "shortcuts are unique")
        XCTAssertNotNil(NSImage(systemSymbolName: "ruler", accessibilityDescription: nil))
    }

    func testDrawsBarsLineAndPlate() throws {
        let ctx = makeBitmap(width: 400, height: 200)
        let r = ruler(CGPoint(x: 50, y: 100), CGPoint(x: 350, y: 100))
        RulerRenderer.render(r, in: ctx)
        XCTAssertEqual(r.label, "50 cm")
        for x in [50, 349] {
            XCTAssertGreaterThan(alpha(ctx, x: x, y: 91), 200, "bar above")
            XCTAssertGreaterThan(alpha(ctx, x: x, y: 109), 200, "bar below")
        }
        XCTAssertGreaterThan(alpha(ctx, x: 100, y: 100), 200, "line")
        let plate = try XCTUnwrap(RulerRenderer.plateRect(r))
        XCTAssertEqual(plate.midX, 200, accuracy: 0.01)
        XCTAssertEqual(plate.midY, 100, accuracy: 0.01)
        // The left margin of the plate is bare, and hides the line.
        let o = 100 * ctx.bytesPerRow + Int(plate.minX + 3) * 4
        XCTAssertEqual(Array(pixels(ctx)[o..<(o + 4)]), [255, 255, 255, 255])
    }

    func testShortRulerPutsItsLabelBeside() throws {
        let level = ruler(CGPoint(x: 100, y: 100), CGPoint(x: 130, y: 100))
        XCTAssertLessThan(try XCTUnwrap(RulerRenderer.plateRect(level)).maxY, 100 - RulerRenderer.barReach(level))
        let upright = ruler(CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 130))
        XCTAssertGreaterThan(try XCTUnwrap(RulerRenderer.plateRect(upright)).minX, 100 + RulerRenderer.barReach(upright))
    }

    func testStaysInsideItsBounds() {
        for end in [CGPoint(x: 320, y: 260), CGPoint(x: 170, y: 160), CGPoint(x: 150, y: 330)] {
            let ctx = makeBitmap(width: 400, height: 400)
            let r = ruler(CGPoint(x: 150, y: 150), end, opacity: 0.5)
            RulerRenderer.render(r, in: ctx)
            XCTAssertGreaterThan(paintedPixelCount(ctx), 0)
            ctx.clear(RulerRenderer.bounds(r).integral)
            XCTAssertEqual(paintedPixelCount(ctx), 0)
        }
    }

    func testPlateContrastsWithTheInk() {
        let white = RulerRenderer.plateColor(for: CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1))
        XCTAssertLessThan(white.components![0], 0.2)
        let dark = RulerRenderer.plateColor(for: CGColor(srgbRed: 0.8, green: 0, blue: 0, alpha: 1))
        XCTAssertEqual(dark.components![0], 1)
    }
}

/// Drives the canvas with the ruler, the way a user would.
final class RulerCanvasTests: XCTestCase {
    private var canvas: CanvasView!

    override func setUp() {
        canvas = CanvasView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        canvas.color = .black
        canvas.tool = .ruler
    }

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: canvas.convert(NSPoint(x: x, y: y), to: nil),
                           modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func click(_ x: CGFloat, _ y: CGFloat) {
        canvas.mouseDown(with: mouse(.leftMouseDown, x, y))
        canvas.mouseUp(with: mouse(.leftMouseUp, x, y))
    }

    private func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) {
        canvas.mouseDown(with: mouse(.leftMouseDown, a.0, a.1))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, b.0, b.1))
        canvas.mouseUp(with: mouse(.leftMouseUp, b.0, b.1))
    }

    private var live: RulerItem? {
        if case .ruler(let r) = canvas.liveItem { return r }
        return nil
    }

    /// Answers the prompt; nil accepts what it suggests.
    private func answer(_ text: String? = nil, unit: LengthUnit? = nil, setScale: Bool = false) {
        guard let p = canvas.rulerPrompt else { return XCTFail("not asking") }
        if let text { p.field.stringValue = text }
        if let unit { p.setUnit(unit) }
        p.scaleCheck.state = setScale ? .on : .off
        p.onDone?(true)
    }

    /// 100 points = 50 cm.
    private func setScale() {
        drag((50, 50), (150, 50))
        answer("50", unit: .cm)
    }

    func testFirstRulerAsksAndSetsTheScale() throws {
        drag((50, 50), (150, 50))
        XCTAssertEqual(try XCTUnwrap(canvas.rulerPrompt).field.stringValue, "")
        XCTAssertEqual(canvas.changeCount, 0, "not placed until it has a length")
        answer("50", unit: .cm)
        XCTAssertEqual(live?.label, "50 cm")
        XCTAssertEqual(try XCTUnwrap(canvas.rulerScale), 0.005, accuracy: 1e-9)
        XCTAssertEqual(canvas.changeCount, 1)
    }

    func testLaterRulersSuggestTheirDistance() throws {
        setScale()
        drag((50, 200), (250, 200))
        XCTAssertEqual(try XCTUnwrap(canvas.rulerPrompt).field.stringValue, "100")
        answer()
        XCTAssertEqual(live?.label, "100 cm")
    }

    func testOverrideKeepsTheScale() throws {
        setScale()
        drag((50, 200), (250, 200))
        answer("80")
        XCTAssertEqual(live?.label, "80 cm")
        XCTAssertEqual(try XCTUnwrap(canvas.rulerScale), 0.005, accuracy: 1e-9)
    }

    func testSetScaleFromThisAndUndo() throws {
        setScale()
        drag((50, 200), (250, 200))
        answer("80", setScale: true)
        XCTAssertEqual(try XCTUnwrap(canvas.rulerScale), 0.004, accuracy: 1e-9)
        canvas.undo()
        XCTAssertEqual(try XCTUnwrap(canvas.rulerScale), 0.005, accuracy: 1e-9)
    }

    func testDraggingAnEndRemeasures() {
        setScale()
        drag((50, 200), (250, 200))
        answer()
        drag((250, 200), (350, 200))
        XCTAssertEqual(live?.label, "150 cm")
    }

    func testDraggingAnEndOfTheScaleRulerCorrectsTheScale() throws {
        setScale()
        drag((150, 50), (250, 50))
        XCTAssertEqual(live?.label, "50 cm")
        XCTAssertEqual(try XCTUnwrap(canvas.rulerScale), 0.0025, accuracy: 1e-9)
    }

    func testClickRetypesInOneUndoStep() {
        setScale()
        click(70, 50)
        answer("1.5", unit: .m)
        XCTAssertEqual(live?.label, "1.5 m")
        XCTAssertEqual(canvas.rulerUnit, .m)
        canvas.undo()
        XCTAssertEqual(live?.label, "50 cm")
    }

    func testUnitRelabelsTheLiveRuler() {
        setScale()
        canvas.rulerUnit = .mm
        XCTAssertEqual(live?.label, "500 mm")
    }

    func testEscapeDropsANewRuler() {
        drag((50, 50), (150, 50))
        canvas.rulerPrompt?.onDone?(false)
        XCTAssertNil(canvas.rulerPrompt)
        XCTAssertNil(canvas.pendingRuler)
        XCTAssertFalse(canvas.canUndo)
        XCTAssertFalse(canvas.hasContent)
    }

    func testUndoDropsANewRuler() {
        drag((50, 50), (150, 50))
        XCTAssertTrue(canvas.canUndo)
        canvas.undo()
        XCTAssertNil(canvas.pendingRuler)
        XCTAssertFalse(canvas.hasContent)
    }

    func testClickingAwayTakesAGoodNumberAndDropsABadOne() {
        drag((50, 50), (150, 50))
        canvas.rulerPrompt?.field.stringValue = "50"
        click(400, 300)
        XCTAssertEqual(live?.label, "50 cm", "placed, and the click did nothing else")

        canvas.clearCanvas()
        drag((50, 50), (150, 50))
        click(400, 300)
        XCTAssertNil(canvas.rulerPrompt)
        XCTAssertFalse(canvas.hasContent)
    }

    func testSavingAndChangingToolSettleIt() {
        drag((50, 50), (150, 50))
        canvas.rulerPrompt?.field.stringValue = "50"
        XCTAssertNotNil(canvas.pngData())
        XCTAssertEqual(live?.label, "50 cm")
        drag((50, 200), (250, 200))
        canvas.tool = .pen
        XCTAssertNil(canvas.rulerPrompt)
        XCTAssertEqual(canvas.changeCount, 2)
    }

    func testColourChangesWhileAsking() {
        drag((50, 50), (150, 50))
        canvas.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        XCTAssertEqual(canvas.pendingRuler?.color.components, [1, 0, 0, 1])
    }

    func testScaleSurvivesCropAndResetsOnClear() {
        setScale()
        canvas.tool = .crop
        drag((10, 10), (500, 300))
        XCTAssertEqual(canvas.tool, .ruler)
        XCTAssertNotNil(canvas.rulerScale)
        canvas.clearCanvas()
        XCTAssertNil(canvas.rulerScale)
        canvas.undo()
        XCTAssertNotNil(canvas.rulerScale)
    }

    func testOpeningAnImageResetsTheScaleButPastingDoesNot() throws {
        setScale()
        let image = try XCTUnwrap(makeBitmap(width: 50, height: 50).makeImage())
        canvas.placeImage(image, replacing: false)
        XCTAssertNotNil(canvas.rulerScale)
        canvas.placeImage(image, replacing: true)
        XCTAssertNil(canvas.rulerScale)
    }
}
