import XCTest
@testable import MacDraw

/// The canvas inside its zooming scroll view, in an off-screen window.
final class ZoomTests: XCTestCase {
    private var window: NSWindow!
    private var scrollView: CanvasScrollView!
    private var canvas: CanvasView { scrollView.canvas }
    private var clip: NSClipView { scrollView.contentView }

    override func setUp() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        let canvas = CanvasView()
        canvas.color = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        scrollView = CanvasScrollView(canvas: canvas)
        scrollView.scrollerStyle = .overlay
        window.contentView = scrollView
        scrollView.tile()
        window.layoutIfNeeded()
        canvas.viewportChanged()
    }

    // MARK: Helpers

    private func mouse(_ type: NSEvent.EventType, window location: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                           clickCount: 1, pressure: 1)!
    }

    /// A mouse event at a point in drawing coordinates.
    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        mouse(type, window: canvas.convert(NSPoint(x: x, y: y), to: nil))
    }

    private func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) {
        canvas.mouseDown(with: mouse(.leftMouseDown, a.0, a.1))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, (a.0 + b.0) / 2, (a.1 + b.1) / 2))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, b.0, b.1))
        canvas.mouseUp(with: mouse(.leftMouseUp, b.0, b.1))
    }

    private func key(_ type: NSEvent.EventType, _ chars: String, keyCode: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                         context: nil, characters: chars, charactersIgnoringModifiers: chars,
                         isARepeat: false, keyCode: keyCode)!
    }

    private var exportSize: CGSize {
        let img = canvas.flattenedImage()!
        return CGSize(width: img.width, height: img.height)
    }

    /// Colour of the exported drawing at a point, as 0–255 RGB.
    private func color(at x: CGFloat, _ y: CGFloat) -> [Int] {
        let img = canvas.flattenedImage()!
        let scale = CGFloat(img.width) / canvas.pageRect.width
        let w = img.width, h = img.height
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = pixels(ctx)
        let o = Int(y * scale) * ctx.bytesPerRow + Int(x * scale) * 4
        return [Int(px[o]), Int(px[o + 1]), Int(px[o + 2])]
    }

    // MARK: Tests

    func testZoomStepsUpAndDownAndStopsAtTheEnds() {
        XCTAssertEqual(CanvasScrollView.nextZoomLevel(from: 1, up: true), 1.5)
        XCTAssertEqual(CanvasScrollView.nextZoomLevel(from: 1, up: false), 0.75)
        XCTAssertEqual(CanvasScrollView.nextZoomLevel(from: 1.2, up: true), 1.5)
        XCTAssertEqual(CanvasScrollView.nextZoomLevel(from: 1.2, up: false), 1)
        XCTAssertEqual(CanvasScrollView.nextZoomLevel(from: 16, up: true), 16)
        XCTAssertEqual(CanvasScrollView.nextZoomLevel(from: 0.1, up: false), 0.1)
    }

    func testZoomInAndOutChangeMagnification() {
        scrollView.zoomIn()
        XCTAssertEqual(scrollView.magnification, 1.5, accuracy: 0.01)
        scrollView.zoomOut()
        scrollView.zoomOut()
        XCTAssertEqual(scrollView.magnification, 0.75, accuracy: 0.01)
        scrollView.actualSize()
        XCTAssertEqual(scrollView.magnification, 1, accuracy: 0.01)
    }

    func testPageIsWhatTheWindowShowsAtActualSize() {
        XCTAssertGreaterThan(clip.frame.width, 0)
        XCTAssertEqual(canvas.pageRect.size, clip.frame.size)
        XCTAssertEqual(canvas.frame.size, clip.frame.size)
    }

    func testZoomDoesNotChangeTheExport() {
        let actual = exportSize
        scrollView.zoom(to: 2)
        XCTAssertEqual(exportSize, actual)
        scrollView.zoom(to: 0.5)
        XCTAssertEqual(exportSize, actual)
    }

    func testZoomedOutTheViewCoversTheWindowAndThePageStaysTopLeft() {
        let page = canvas.pageRect
        scrollView.zoom(to: 0.5)
        XCTAssertEqual(canvas.pageRect, page)
        XCTAssertGreaterThanOrEqual(canvas.frame.width, clip.bounds.width - 0.5)
        XCTAssertGreaterThanOrEqual(canvas.frame.height, clip.bounds.height - 0.5)
        XCTAssertEqual(clip.bounds.origin, .zero)
    }

    func testDrawingLandsInTheRightPlaceWhenZoomedIn() {
        scrollView.magnification = 2
        clip.scroll(to: .zero)
        scrollView.reflectScrolledClipView(clip)
        let a = canvas.convert(NSPoint(x: 0, y: 0), to: nil)
        let b = canvas.convert(NSPoint(x: 10, y: 0), to: nil)
        XCTAssertEqual(b.x - a.x, 20, accuracy: 0.01, "on screen, 10 points of drawing are 20 points wide")

        canvas.tool = .line
        drag((20, 30), (80, 30))
        XCTAssertTrue(color(at: 50, 30).allSatisfy { $0 < 100 }, "the line")
        XCTAssertTrue(color(at: 50, 60).allSatisfy { $0 > 245 }, "blank below it")
    }

    func testZoomToFitMakesACroppedPageFillTheWindow() {
        canvas.tool = .crop
        drag((0, 0), (200, 150))
        XCTAssertEqual(canvas.pageRect.size, CGSize(width: 200, height: 150))
        scrollView.zoomToFit()
        let expected = min(clip.frame.width / 200, clip.frame.height / 150)
        XCTAssertEqual(scrollView.magnification, expected, accuracy: 0.01)
    }

    func testSpaceDragScrollsWithoutDrawing() {
        scrollView.magnification = 2
        clip.scroll(to: .zero)
        scrollView.reflectScrolledClipView(clip)

        canvas.keyDown(with: key(.keyDown, " ", keyCode: 49))
        XCTAssertTrue(canvas.isSpacePanning)
        canvas.mouseDown(with: mouse(.leftMouseDown, window: NSPoint(x: 300, y: 200)))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, window: NSPoint(x: 250, y: 250)))
        canvas.mouseUp(with: mouse(.leftMouseUp, window: NSPoint(x: 200, y: 300)))
        canvas.keyUp(with: key(.keyUp, " ", keyCode: 49))

        // Dragged 100 window points left and up at 200%: 50 drawing points right and down.
        XCTAssertEqual(clip.bounds.origin.x, 50, accuracy: 0.5)
        XCTAssertEqual(clip.bounds.origin.y, 50, accuracy: 0.5)
        XCTAssertFalse(canvas.isSpacePanning)
        XCTAssertFalse(canvas.canUndo, "nothing was drawn")
    }

    func testCanvasWithoutAScrollViewUsesItsBounds() {
        let bare = CanvasView(frame: NSRect(x: 0, y: 0, width: 200, height: 150))
        XCTAssertEqual(bare.pageRect, bare.bounds)
    }
}
