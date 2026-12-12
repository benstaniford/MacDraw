import XCTest
@testable import MacDraw

/// The Select tool: lifting part of the drawing, then moving, scaling, deleting or copying it.
final class SelectionTests: XCTestCase {
    private var canvas: CanvasView!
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

    private func click(_ x: CGFloat, _ y: CGFloat) {
        canvas.mouseDown(with: mouse(.leftMouseDown, x, y))
        canvas.mouseUp(with: mouse(.leftMouseUp, x, y))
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

    private func pressEsc() { press("\u{1b}", keyCode: 53) }

    /// A filled black square from (20, 20) to (60, 60).
    private func drawSquare() {
        canvas.tool = .shape
        canvas.shapeKind = .rectangle
        canvas.fillStyle = .filled
        drag((20, 20), (60, 60))
        canvas.tool = .select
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

    // MARK: Tool

    func testMPicksSelect() {
        press("m")
        XCTAssertEqual(canvas.tool, .select)
        XCTAssertFalse(Tool.select.isReturnTarget)
    }

    // MARK: Moving

    func testDragMovesTheSelectionInOneUndoStep() {
        drawSquare()
        drag((10, 10), (70, 70))
        XCTAssertTrue(canvas.hasSelection)
        XCTAssertEqual(canvas.changeCount, 1, "selecting alone changes nothing")

        drag((40, 40), (140, 80)) // by (100, 40)
        pressEsc()
        XCTAssertFalse(canvas.hasSelection)
        XCTAssertEqual(canvas.changeCount, 2)
        XCTAssertTrue(isWhite(40, 40), "the old place is empty")
        XCTAssertTrue(isDark(140, 80), "the square is in its new place")

        canvas.undo()
        XCTAssertTrue(isDark(40, 40))
        XCTAssertTrue(isWhite(140, 80))
        canvas.redo()
        XCTAssertTrue(isDark(140, 80))
    }

    func testDroppingWithoutMovingRecordsNothing() {
        drawSquare()
        drag((10, 10), (70, 70))
        click(150, 120) // away from it
        XCTAssertFalse(canvas.hasSelection)
        XCTAssertEqual(canvas.changeCount, 1)
        XCTAssertTrue(isDark(40, 40), "put back where it was")
    }

    func testUndoWhileLiftedPutsItBack() {
        drawSquare()
        drag((10, 10), (70, 70))
        drag((40, 40), (140, 80))
        XCTAssertTrue(canvas.canUndo)
        canvas.undo()
        XCTAssertFalse(canvas.hasSelection)
        XCTAssertTrue(isDark(40, 40))
        XCTAssertTrue(isWhite(140, 80))
        XCTAssertEqual(canvas.changeCount, 1)
    }

    func testChangingToolDropsTheSelection() {
        drawSquare()
        drag((10, 10), (70, 70))
        drag((40, 40), (140, 80))
        canvas.tool = .pen
        XCTAssertFalse(canvas.hasSelection)
        XCTAssertTrue(isDark(140, 80))
    }

    func testArrowKeysNudge() {
        drawSquare()
        drag((10, 10), (70, 70))
        for _ in 0..<3 { press("", keyCode: 124) } // right
        pressEsc()
        XCTAssertTrue(isDark(62, 40), "moved 3 points right")
        XCTAssertTrue(isWhite(20, 40))
    }

    func testDraggingAwayStartsANewSelection() {
        drawSquare()
        drag((10, 10), (70, 70))
        drag((100, 90), (190, 140))
        XCTAssertTrue(canvas.hasSelection)
        XCTAssertEqual(canvas.changeCount, 1)
        XCTAssertTrue(isDark(40, 40), "the first one was put back")
    }

    func testTinySelectionIsIgnored() {
        drawSquare()
        drag((10, 10), (11, 11))
        XCTAssertFalse(canvas.hasSelection)
    }

    // MARK: Scaling

    func testDraggingTheCornerHandleScales() {
        drawSquare()
        drag((10, 10), (70, 70)) // selection is 10...70
        drag((70, 70), (130, 130)) // bottom-right handle: twice the size
        pressEsc()
        XCTAssertTrue(isDark(100, 100), "the scaled square reaches here")
        XCTAssertTrue(isDark(30, 30))
        XCTAssertEqual(canvas.changeCount, 2)
    }

    // MARK: Delete, cut, copy

    func testDeleteClearsTheSelection() {
        drawSquare()
        drag((10, 10), (70, 70))
        press("\u{7f}", keyCode: 51)
        XCTAssertFalse(canvas.hasSelection)
        XCTAssertTrue(isWhite(40, 40))
        XCTAssertEqual(canvas.changeCount, 2)
        canvas.undo()
        XCTAssertTrue(isDark(40, 40))
    }

    func testCopyPutsJustTheSelectionOnThePasteboard() throws {
        drawSquare()
        drag((10, 10), (70, 70))
        let pb = NSPasteboard(name: NSPasteboard.Name("MacDrawTests-\(UUID().uuidString)"))
        addTeardownBlock { pb.releaseGlobally() }
        XCTAssertTrue(canvas.copySelection(to: pb))
        let img = try XCTUnwrap(ImageImport.image(from: pb))
        XCTAssertEqual(img.width, Int(60 * scale))
        XCTAssertEqual(img.height, Int(60 * scale))
        XCTAssertTrue(canvas.hasSelection, "copying leaves it selected")
    }

    func testNothingToCopyWithoutASelection() {
        let pb = NSPasteboard(name: NSPasteboard.Name("MacDrawTests-\(UUID().uuidString)"))
        addTeardownBlock { pb.releaseGlobally() }
        XCTAssertFalse(canvas.copySelection(to: pb))
    }

    // MARK: Geometry

    func testHandleHitTesting() {
        let r = CGRect(x: 10, y: 10, width: 100, height: 50)
        XCTAssertEqual(SelectionHandle.hit(CGPoint(x: 12, y: 8), on: r, radius: 5), .topLeft)
        XCTAssertEqual(SelectionHandle.hit(CGPoint(x: 60, y: 61), on: r, radius: 5), .bottom)
        XCTAssertNil(SelectionHandle.hit(CGPoint(x: 60, y: 35), on: r, radius: 5))
    }

    func testResizeMovesOnlyTheDraggedEdges() {
        let r = CGRect(x: 10, y: 10, width: 100, height: 50)
        XCTAssertEqual(SelectionHandle.right.resize(r, to: CGPoint(x: 150, y: 999), keepAspect: false),
                       CGRect(x: 10, y: 10, width: 140, height: 50))
        XCTAssertEqual(SelectionHandle.topLeft.resize(r, to: CGPoint(x: 0, y: 0), keepAspect: false),
                       CGRect(x: 0, y: 0, width: 110, height: 60))
    }

    func testResizeNeverTurnsInsideOut() {
        let r = CGRect(x: 10, y: 10, width: 100, height: 50)
        let squashed = SelectionHandle.left.resize(r, to: CGPoint(x: 500, y: 0), keepAspect: false)
        XCTAssertEqual(squashed.maxX, 110)
        XCTAssertGreaterThanOrEqual(squashed.width, 1)
    }

    func testShiftKeepsTheShapeOnACorner() {
        let r = CGRect(x: 0, y: 0, width: 100, height: 50)
        let scaled = SelectionHandle.bottomRight.resize(r, to: CGPoint(x: 200, y: 60), keepAspect: true)
        XCTAssertEqual(scaled, CGRect(x: 0, y: 0, width: 200, height: 100))
    }
}
