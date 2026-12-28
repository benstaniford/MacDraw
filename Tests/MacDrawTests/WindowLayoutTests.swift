import XCTest
@testable import MacDraw

/// Builds the real window layout off screen and checks Auto Layout leaves the window alone.
final class WindowLayoutTests: XCTestCase {
    private func makeWindow(width: CGFloat, height: CGFloat, tool: Tool = .pen) -> (NSWindow, CanvasView, NSView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        let content = NSView()
        window.contentView = content
        let canvas = CanvasView()
        canvas.tool = tool
        let palette = ToolPalette()
        let bar = TopBar(canvas: canvas, dragTile: DragTile(), target: NSObject(),
                         undo: NSSelectorFromString("undo:"), clear: NSSelectorFromString("clear:"),
                         save: NSSelectorFromString("save:"), settings: NSSelectorFromString("settings:"))
        AppDelegate.layOut(content: content, bar: bar.view, palette: palette, canvas: canvas, status: NSView())
        bar.sync()
        window.layoutIfNeeded()
        return (window, canvas, palette)
    }

    /// A 1-point-tall separator once squashed the window to just the top and status bars.
    func testWindowKeepsItsHeight() {
        let (window, canvas, palette) = makeWindow(width: 1200, height: 780)
        XCTAssertEqual(window.contentLayoutRect.height, 780, accuracy: 1)
        XCTAssertGreaterThan(canvas.frame.height, 650)
        XCTAssertEqual(palette.frame.height, canvas.frame.height, accuracy: 1)
    }

    func testCanvasFillsTheWidthBesideThePalette() {
        let (window, canvas, _) = makeWindow(width: 1200, height: 780)
        XCTAssertEqual(window.contentLayoutRect.width, 1200, accuracy: 1)
        XCTAssertEqual(canvas.frame.width, 1200 - ToolPalette.width - 1, accuracy: 1)
    }

    /// The canvas once painted white over the whole window, hiding the toolbars.
    func testCanvasDoesNotPaintOutsideItsBounds() throws {
        let (window, canvas, _) = makeWindow(width: 1200, height: 780)
        let content = try XCTUnwrap(window.contentView)
        let rep = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: rep)

        func isWhite(_ x: Int, _ y: Int) -> Bool {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
            return c.alphaComponent > 0.99 && c.redComponent > 0.99 && c.greenComponent > 0.99 && c.blueComponent > 0.99
        }
        let scale = CGFloat(rep.pixelsHigh) / content.bounds.height
        let canvasMid = canvas.convert(NSPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil)
        XCTAssertTrue(isWhite(Int(canvasMid.x * scale), Int((content.bounds.height - canvasMid.y) * scale)),
                      "canvas itself should be white")
        // The status bar strip along the bottom (an empty view here) must not be painted white.
        let statusY = Int((content.bounds.height - 10) * scale)
        XCTAssertFalse(isWhite(Int(600 * scale), statusY), "canvas painted over the status bar")
    }

    func testTopBarFitsTheMinimumWindowWidthWithTheRuler() {
        let (window, _, _) = makeWindow(width: 980, height: 480, tool: .ruler)
        XCTAssertEqual(window.contentLayoutRect.width, 980, accuracy: 1, "top bar forced the window wider")
    }

    func testTopBarFitsTheMinimumWindowWidth() {
        let (window, _, _) = makeWindow(width: 980, height: 480)
        XCTAssertEqual(window.contentLayoutRect.width, 980, accuracy: 1, "top bar forced the window wider")
        XCTAssertEqual(window.contentLayoutRect.height, 480, accuracy: 1)
    }
}
