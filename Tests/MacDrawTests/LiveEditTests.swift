import XCTest
@testable import MacDraw

/// The last shape or text placed stays editable until the next action turns it into pixels.
final class LiveEditTests: XCTestCase {
    private var canvas: CanvasView!
    private var scale: CGFloat = 1
    private let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)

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

    private func click(_ x: CGFloat, _ y: CGFloat) {
        canvas.mouseDown(with: mouse(.leftMouseDown, x, y))
        canvas.mouseUp(with: mouse(.leftMouseUp, x, y))
    }

    private func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) {
        canvas.mouseDown(with: mouse(.leftMouseDown, a.0, a.1))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, (a.0 + b.0) / 2, (a.1 + b.1) / 2))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, b.0, b.1))
        canvas.mouseUp(with: mouse(.leftMouseUp, b.0, b.1))
    }

    private func press(_ chars: String, keyCode: UInt16) {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                 context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                 isARepeat: false, keyCode: keyCode)!
        canvas.keyDown(with: e)
    }

    /// A filled black square from (20, 20) to (60, 60), left live.
    private func drawSquare() {
        canvas.tool = .shape
        canvas.shapeKind = .rectangle
        canvas.fillStyle = .filled
        drag((20, 20), (60, 60))
    }

    private var liveShape: ShapeItem? {
        if case .shape(let s) = canvas.liveItem { return s }
        return nil
    }

    private var liveText: TextItem? {
        if case .text(let t) = canvas.liveItem { return t }
        return nil
    }

    private var editor: TextEditorView? {
        canvas.subviews.compactMap { $0 as? TextEditorView }.first
    }

    /// Types `string` at (x, y) with the Text tool and finishes it.
    private func placeText(_ string: String, at x: CGFloat, _ y: CGFloat) {
        canvas.tool = .text
        click(x, y)
        editor?.string = string
        canvas.commitText()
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

    private func isDark(_ x: CGFloat, _ y: CGFloat) -> Bool { color(at: x, y).allSatisfy { $0 < 100 } }
    private func isWhite(_ x: CGFloat, _ y: CGFloat) -> Bool { color(at: x, y).allSatisfy { $0 > 245 } }
    private func isRed(_ x: CGFloat, _ y: CGFloat) -> Bool { color(at: x, y) == [255, 0, 0] }

    // MARK: Shapes

    func testPlacedShapeStaysLiveAndIsExported() {
        drawSquare()
        XCTAssertNotNil(liveShape)
        XCTAssertTrue(isDark(40, 40))
        XCTAssertEqual(canvas.changeCount, 1)
    }

    func testDraggingTheMiddleMovesItInOneUndoStep() {
        drawSquare()
        drag((40, 40), (140, 90))
        XCTAssertTrue(isWhite(40, 40), "old place")
        XCTAssertTrue(isDark(140, 90), "new place")

        canvas.undo()
        XCTAssertTrue(isDark(40, 40))
        XCTAssertTrue(isWhite(140, 90))
        XCTAssertNotNil(canvas.liveItem, "still editable after undoing an edit")

        canvas.undo()
        XCTAssertTrue(isWhite(40, 40))
        XCTAssertNil(canvas.liveItem)

        canvas.redo()
        canvas.redo()
        XCTAssertTrue(isDark(140, 90), "redo moves it again")
    }

    func testCornerHandleResizes() {
        drawSquare()
        drag((60, 60), (100, 100))
        XCTAssertEqual(liveShape?.rect, CGRect(x: 20, y: 20, width: 80, height: 80))
        XCTAssertTrue(isDark(90, 90))
        canvas.undo()
        XCTAssertTrue(isWhite(90, 90))
    }

    func testLineEndHandleMovesOnlyThatEnd() {
        canvas.tool = .line
        canvas.currentSize = 4
        drag((20, 40), (100, 40))
        drag((100, 40), (100, 120))
        XCTAssertEqual(liveShape?.start, CGPoint(x: 20, y: 40))
        XCTAssertEqual(liveShape?.end, CGPoint(x: 100, y: 120))
        XCTAssertTrue(isDark(60, 80), "middle of the new line")
        XCTAssertTrue(isWhite(60, 40), "middle of the old line")
    }

    func testColourAndFillApplyToTheLiveShapeEachOneUndoStep() {
        drawSquare()
        canvas.color = red
        XCTAssertTrue(isRed(40, 40))
        canvas.fillStyle = .outline
        XCTAssertTrue(isWhite(40, 40))

        canvas.undo()
        XCTAssertTrue(isRed(40, 40), "filled again")
        canvas.undo()
        XCTAssertTrue(isDark(40, 40), "black again")
    }

    func testAQuickRunOfSizeChangesIsOneUndoStep() {
        canvas.tool = .shape
        canvas.currentSize = 2
        drag((20, 20), (60, 60))
        for w in 3...10 { canvas.currentSize = CGFloat(w) }
        XCTAssertEqual(liveShape?.width, 10)
        canvas.undo()
        XCTAssertEqual(liveShape?.width, 2)
    }

    func testShapeKindChangesTheLiveShape() {
        drawSquare()
        canvas.shapeKind = .ellipse
        XCTAssertEqual(liveShape?.kind, .ellipse)
        XCTAssertTrue(isWhite(22, 22), "corner outside the ellipse")
    }

    func testArrowKeysNudge() {
        drawSquare()
        press("\u{F703}", keyCode: 124)
        press("\u{F703}", keyCode: 124)
        XCTAssertEqual(liveShape?.rect.minX, 22)
        canvas.undo()
        XCTAssertEqual(liveShape?.rect.minX, 20, "a quick run of nudges is one step")
    }

    // MARK: Becoming pixels

    func testChangingToolBakesIt() {
        drawSquare()
        canvas.tool = .pen
        XCTAssertNil(canvas.liveItem)
        canvas.color = red
        XCTAssertTrue(isDark(40, 40), "no longer takes on the colour")
        canvas.tool = .shape
        drag((30, 30), (50, 50))
        XCTAssertEqual(liveShape?.rect, CGRect(x: 30, y: 30, width: 20, height: 20), "a drag on it draws a new shape")
    }

    func testDrawingAwayFromItStartsANewShapeAndBakesTheOld() {
        drawSquare()
        drag((100, 100), (140, 140))
        XCTAssertEqual(liveShape?.rect, CGRect(x: 100, y: 100, width: 40, height: 40))
        canvas.color = red
        XCTAssertTrue(isDark(40, 40), "old square stays black")
        XCTAssertTrue(isRed(120, 120))
    }

    func testEscBakesIt() {
        drawSquare()
        press("\u{1b}", keyCode: 53)
        XCTAssertNil(canvas.liveItem)
        XCTAssertTrue(isDark(40, 40))
    }

    func testEditsFoldIntoTheItemTheyChange() {
        let a = ShapeItem(kind: .rectangle, start: .zero, end: CGPoint(x: 10, y: 10),
                          color: CGColor(red: 0, green: 0, blue: 0, alpha: 1), width: 1,
                          fillStyle: .outline, arrowHeads: .end)
        var b = a
        b.width = 5
        let r = CanvasItem.resolved([.clear, .shape(a), .edit(.shape(b))])
        XCTAssertEqual(r.count, 2)
        guard case .shape(let s) = r[1] else { return XCTFail("expected the shape") }
        XCTAssertEqual(s.width, 5)
    }

    // MARK: Text

    func testTextStaysLiveAndTakesOnFontChanges() {
        placeText("Hello", at: 20, 20)
        XCTAssertEqual(liveText?.string, "Hello")
        canvas.textStyle.size = 40
        XCTAssertEqual(liveText?.style.size, 40)
        canvas.undo()
        XCTAssertEqual(liveText?.style.size, 24)
    }

    func testDraggingTextMovesIt() {
        placeText("Hello", at: 20, 20)
        let f = TextRenderer.frame(liveText!)
        drag((f.midX, f.midY), (f.midX + 50, f.midY + 40))
        XCTAssertEqual(liveText?.origin, CGPoint(x: 70, y: 60))
        XCTAssertFalse(canvas.isEditingText)
    }

    func testClickingTextReopensItAndRetypingIsOneUndoStep() {
        placeText("Hello", at: 20, 20)
        let f = TextRenderer.frame(liveText!)
        click(f.midX, f.midY)
        XCTAssertTrue(canvas.isEditingText)
        XCTAssertEqual(editor?.string, "Hello")
        editor?.string = "Help"
        canvas.commitText()
        XCTAssertEqual(liveText?.string, "Help")
        canvas.undo()
        XCTAssertEqual(liveText?.string, "Hello")
    }

    func testUndoWhileRetypingLeavesTheTextAsItWas() {
        placeText("Hello", at: 20, 20)
        let f = TextRenderer.frame(liveText!)
        click(f.midX, f.midY)
        editor?.string = "Oops"
        canvas.undo()
        XCTAssertFalse(canvas.isEditingText)
        XCTAssertEqual(liveText?.string, "Hello")
    }

    func testClickingAwayWithTheTextToolStartsNewText() {
        placeText("Hello", at: 20, 20)
        click(150, 120)
        XCTAssertTrue(canvas.isEditingText)
        XCTAssertNil(canvas.liveItem, "the old text is now pixels")
    }
}
