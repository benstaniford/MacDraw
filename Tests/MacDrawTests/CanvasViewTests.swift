import XCTest
@testable import MacDraw

final class CanvasViewTests: XCTestCase {
    private var canvas: CanvasView!

    override func setUp() {
        canvas = CanvasView(frame: NSRect(x: 0, y: 0, width: 200, height: 150))
    }

    func testStartsEmptyWithPen() {
        XCTAssertEqual(canvas.tool, .pen)
        XCTAssertFalse(canvas.hasContent)
        XCTAssertFalse(canvas.canUndo)
        XCTAssertFalse(canvas.canRedo)
    }

    func testToggleEraserReturnsToLastDrawingTool() {
        canvas.tool = .pencil
        canvas.toggleEraser()
        XCTAssertEqual(canvas.tool, .eraser)
        canvas.toggleEraser()
        XCTAssertEqual(canvas.tool, .pencil)
    }

    func testSwapPenPencil() {
        canvas.swapPenPencil()
        XCTAssertEqual(canvas.tool, .pencil)
        canvas.swapPenPencil()
        XCTAssertEqual(canvas.tool, .pen)
    }

    func testEachToolKeepsItsOwnSize() {
        canvas.tool = .pen
        canvas.currentSize = 10
        canvas.tool = .eraser
        canvas.currentSize = 50
        canvas.tool = .pen
        XCTAssertEqual(canvas.currentSize, 10)
    }

    func testSizeIsClamped() {
        canvas.currentSize = 0
        XCTAssertEqual(canvas.currentSize, 1)
        canvas.currentSize = 1000
        XCTAssertEqual(canvas.currentSize, 200)
    }

    func testAdjustSizeAlwaysMovesAtLeastOne() {
        canvas.currentSize = 2
        canvas.adjustSize(smaller: false)
        XCTAssertEqual(canvas.currentSize, 3)
        canvas.currentSize = 100
        canvas.adjustSize(smaller: false)
        XCTAssertEqual(canvas.currentSize, 125)
        canvas.adjustSize(smaller: true)
        XCTAssertEqual(canvas.currentSize, 100)
        canvas.currentSize = 1
        canvas.adjustSize(smaller: true)
        XCTAssertEqual(canvas.currentSize, 1)
    }

    func testClearOnEmptyCanvasDoesNothing() {
        canvas.clearCanvas()
        XCTAssertFalse(canvas.canUndo)
        XCTAssertEqual(canvas.changeCount, 0)
    }

    func testStateChangeCallbackFires() {
        var calls = 0
        canvas.onStateChange = { calls += 1 }
        canvas.tool = .pencil
        canvas.color = .red
        XCTAssertEqual(calls, 2)
    }

    func testBlankCanvasExportsWhitePNG() throws {
        let img = try XCTUnwrap(canvas.flattenedImage())
        XCTAssertGreaterThan(img.width, 0)
        let data = try XCTUnwrap(canvas.pngData())
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47], "PNG signature")
    }
}
