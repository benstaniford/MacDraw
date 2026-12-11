import XCTest
@testable import MacDraw

/// Builds the real window layout off screen and checks Auto Layout leaves the window alone.
final class WindowLayoutTests: XCTestCase {
    private func makeWindow(width: CGFloat, height: CGFloat) -> (NSWindow, CanvasView, NSView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        let content = NSView()
        window.contentView = content
        let canvas = CanvasView()
        let palette = ToolPalette()
        let bar = TopBar(canvas: canvas, dragTile: DragTile(), target: NSObject(),
                         undo: NSSelectorFromString("undo:"), clear: NSSelectorFromString("clear:"),
                         save: NSSelectorFromString("save:"))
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

    func testTopBarFitsTheMinimumWindowWidth() {
        let (window, _, _) = makeWindow(width: 980, height: 480)
        XCTAssertEqual(window.contentLayoutRect.width, 980, accuracy: 1, "top bar forced the window wider")
        XCTAssertEqual(window.contentLayoutRect.height, 480, accuracy: 1)
    }
}
