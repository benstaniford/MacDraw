import XCTest
@testable import MacDraw

/// Drives the canvas with synthesised mouse and key events, the way a user would.
final class CanvasToolTests: XCTestCase {
    private var canvas: CanvasView!
    /// Exported pixels per point, fixed by the screen, so measured before any crop.
    private var scale: CGFloat = 1

    override func setUp() {
        canvas = CanvasView(frame: NSRect(x: 0, y: 0, width: 200, height: 150))
        canvas.color = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        scale = CGFloat(canvas.flattenedImage()!.width) / 200
    }

    // MARK: Helpers

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat,
                       _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: canvas.convert(NSPoint(x: x, y: y), to: nil),
                           modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func click(_ x: CGFloat, _ y: CGFloat, _ flags: NSEvent.ModifierFlags = []) {
        canvas.mouseDown(with: mouse(.leftMouseDown, x, y, flags))
        canvas.mouseUp(with: mouse(.leftMouseUp, x, y, flags))
    }

    private func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ flags: NSEvent.ModifierFlags = []) {
        canvas.mouseDown(with: mouse(.leftMouseDown, a.0, a.1, flags))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, (a.0 + b.0) / 2, (a.1 + b.1) / 2, flags))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, b.0, b.1, flags))
        canvas.mouseUp(with: mouse(.leftMouseUp, b.0, b.1, flags))
    }

    private func press(_ chars: String, keyCode: UInt16 = 0) {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                 context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                 isARepeat: false, keyCode: keyCode)!
        canvas.keyDown(with: e)
    }

    private var exported: CGImage { canvas.flattenedImage()! }

    /// Colour of the exported drawing at a point, as 0–255 RGB.
    private func color(at x: CGFloat, _ y: CGFloat) -> [Int] {
        let img = exported
        let w = img.width, h = img.height
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h)) // row 0 of memory is the top
        let px = pixels(ctx)
        let o = Int(y * scale) * ctx.bytesPerRow + Int(x * scale) * 4
        return [Int(px[o]), Int(px[o + 1]), Int(px[o + 2])]
    }

    private func isDark(_ c: [Int]) -> Bool { c.allSatisfy { $0 < 100 } }
    private func isWhite(_ c: [Int]) -> Bool { c.allSatisfy { $0 > 245 } }

    // MARK: Tools

    func testEveryToolHasItsOwnKey() {
        XCTAssertEqual(Set(Tool.allCases.map(\.shortcut)).count, Tool.allCases.count)
    }

    func testKeysPickTools() {
        press("l")
        XCTAssertEqual(canvas.tool, .line)
        press("r")
        XCTAssertEqual(canvas.tool, .shape)
        press("f")
        XCTAssertEqual(canvas.tool, .fill)
    }

    func testOneOffToolsHandBackToTheLastTool() {
        canvas.tool = .shape
        canvas.tool = .eyedropper
        canvas.tool = .crop
        canvas.tool = .eraser
        XCTAssertEqual(canvas.lastDrawingTool, .shape)
    }

    func testRectangleDragDrawsAnOutlineAndUndoes() {
        canvas.tool = .shape
        canvas.shapeKind = .rectangle
        drag((20, 20), (120, 100))
        XCTAssertTrue(canvas.hasContent)
        XCTAssertEqual(canvas.changeCount, 1)
        XCTAssertTrue(isDark(color(at: 20, 60)), "left edge")
        XCTAssertTrue(isWhite(color(at: 70, 60)), "inside")

        canvas.undo()
        XCTAssertFalse(canvas.hasContent)
        XCTAssertTrue(isWhite(color(at: 20, 60)))
        canvas.redo()
        XCTAssertTrue(isDark(color(at: 20, 60)))
    }

    func testShiftMakesASquare() {
        canvas.tool = .shape
        canvas.shapeKind = .rectangle
        drag((20, 20), (120, 50), .shift)
        XCTAssertTrue(isDark(color(at: 70, 120)), "bottom edge of a 100-point square")
    }

    func testTinyDragDrawsNothing() {
        canvas.tool = .line
        drag((50, 50), (51, 50))
        XCTAssertEqual(canvas.changeCount, 0)
    }

    func testLineAndArrow() {
        canvas.tool = .line
        drag((20, 40), (180, 40))
        XCTAssertTrue(isDark(color(at: 100, 40)))
        canvas.tool = .arrow
        drag((20, 100), (180, 100))
        XCTAssertTrue(isDark(color(at: 100, 100)))
        XCTAssertEqual(canvas.changeCount, 2)
    }

    func testPencilMediumChangesWhatIsDrawn() {
        canvas.tool = .pencil
        canvas.currentSize = 10
        drag((20, 75), (180, 75))
        let graphite = exported.dataProvider?.data as Data?
        canvas.undo()
        canvas.pencilKind = .charcoal
        drag((20, 75), (180, 75))
        XCTAssertNotEqual(exported.dataProvider?.data as Data?, graphite)
    }

    func testPenTipSurvivesUndoReplay() {
        canvas.tool = .pen
        canvas.penTip = .calligraphy
        canvas.currentSize = 10
        drag((20, 20), (120, 120))
        let before = exported.dataProvider?.data as Data?
        canvas.penTip = .round
        canvas.tool = .line
        drag((20, 140), (180, 140))
        canvas.undo() // replays the calligraphy stroke from the list
        XCTAssertEqual(exported.dataProvider?.data as Data?, before)
    }

    func testSmoothedStrokeStillReachesWhereThePenLifted() {
        canvas.tool = .pen
        canvas.currentSize = 6
        canvas.smoothing = .high
        drag((20, 75), (180, 75))
        XCTAssertTrue(isDark(color(at: 176, 75)), "stroke stopped short of the pen")
        XCTAssertTrue(isDark(color(at: 100, 75)))
    }

    func testSprayPaints() {
        canvas.tool = .spray
        click(100, 75)
        XCTAssertTrue(canvas.hasContent)
    }

    func testFillThenFillAgainWithTheSameColourDoesNothing() {
        canvas.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        canvas.tool = .fill
        click(100, 75)
        XCTAssertEqual(color(at: 100, 75), [255, 0, 0])
        XCTAssertEqual(color(at: 2, 2), [255, 0, 0], "blank canvas fills edge to edge")
        XCTAssertEqual(canvas.changeCount, 1)
        click(50, 50)
        XCTAssertEqual(canvas.changeCount, 1)
    }

    func testFillStopsAtAShape() {
        canvas.tool = .shape
        canvas.currentSize = 3
        drag((40, 40), (160, 110))
        canvas.color = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        canvas.tool = .fill
        click(100, 75)
        XCTAssertEqual(color(at: 100, 75), [0, 0, 255], "inside")
        XCTAssertTrue(isWhite(color(at: 10, 10)), "outside")
    }

    func testEyeDropperPicksAndHandsBack() {
        canvas.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        canvas.tool = .fill
        click(100, 75)
        canvas.color = .blue
        canvas.tool = .eyedropper
        click(30, 30)
        XCTAssertEqual(canvas.color.usingColorSpace(.sRGB)?.redComponent, 1)
        XCTAssertEqual(canvas.color.usingColorSpace(.sRGB)?.blueComponent, 0)
        XCTAssertEqual(canvas.tool, .fill)
    }

    func testOptionClickPicksWithoutDrawing() {
        canvas.tool = .pen
        canvas.color = .blue
        click(30, 30, .option)
        XCTAssertEqual(canvas.color.usingColorSpace(.sRGB)?.blueComponent, 1, "picked the white background")
        XCTAssertEqual(canvas.color.usingColorSpace(.sRGB)?.redComponent, 1)
        XCTAssertEqual(canvas.changeCount, 0)
        XCTAssertEqual(canvas.tool, .pen)
    }

    // MARK: Crop

    func testCropShrinksTheExportAndUndoes() {
        let fullWidth = exported.width
        canvas.tool = .crop
        drag((10, 10), (110, 60))
        XCTAssertEqual(exported.width, Int(100 * scale))
        XCTAssertEqual(exported.height, Int(50 * scale))
        XCTAssertEqual(canvas.tool, .pen, "back to the last tool")
        canvas.undo()
        XCTAssertEqual(exported.width, fullWidth)
    }

    func testCropMovesTheKeptPartToTheTopLeft() {
        canvas.tool = .line
        drag((60, 50), (180, 50))
        canvas.tool = .crop
        drag((50, 40), (150, 90))
        XCTAssertTrue(isDark(color(at: 50, 10)), "the line, now 10 points down from the top")
    }

    func testTinyCropIsIgnored() {
        canvas.tool = .crop
        drag((10, 10), (12, 12))
        XCTAssertEqual(canvas.changeCount, 0)
        XCTAssertEqual(canvas.tool, .crop)
    }

    func testClearAfterCropGoesBackToFullSize() {
        let fullWidth = exported.width
        canvas.tool = .crop
        drag((10, 10), (110, 60))
        canvas.clearCanvas()
        XCTAssertEqual(exported.width, fullWidth)
    }

    func testEscCancelsADrag() {
        canvas.tool = .shape
        canvas.mouseDown(with: mouse(.leftMouseDown, 20, 20))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, 120, 100))
        press("\u{1b}", keyCode: 53)
        canvas.mouseUp(with: mouse(.leftMouseUp, 120, 100))
        XCTAssertEqual(canvas.changeCount, 0)
    }

    // MARK: Text

    func testTextBoxOpensAndClosesWhenEmpty() {
        canvas.tool = .text
        click(40, 40)
        XCTAssertTrue(canvas.isEditingText)
        canvas.tool = .pen
        XCTAssertFalse(canvas.isEditingText)
        XCTAssertEqual(canvas.changeCount, 0, "empty text adds nothing")
    }

    func testUndoWhileTypingClosesTheBox() {
        canvas.tool = .text
        click(40, 40)
        XCTAssertTrue(canvas.canUndo)
        canvas.undo()
        XCTAssertFalse(canvas.isEditingText)
    }

    func testBracketsChangeFontSizeWithTheTextTool() {
        canvas.tool = .text
        canvas.textStyle.size = 20
        canvas.adjustSize(smaller: false)
        XCTAssertEqual(canvas.textStyle.size, 24)
        canvas.adjustSize(smaller: true)
        XCTAssertEqual(canvas.textStyle.size, 20)
    }
}
