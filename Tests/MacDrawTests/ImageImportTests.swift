import XCTest
@testable import MacDraw

/// Pasting, dropping and opening pictures.
final class ImageImportTests: XCTestCase {
    private var canvas: CanvasView!
    /// Exported pixels per point, fixed by the screen.
    private var scale: CGFloat = 1

    override func setUp() {
        canvas = CanvasView(frame: NSRect(x: 0, y: 0, width: 200, height: 150))
        canvas.color = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        scale = CGFloat(canvas.flattenedImage()!.width) / 200
    }

    // MARK: Helpers

    /// A solid red picture of the given size in points, at the screen's scale.
    private func redImage(_ w: CGFloat, _ h: CGFloat) -> CGImage {
        let pw = Int(w * scale), ph = Int(h * scale)
        let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        return ctx.makeImage()!
    }

    private func png(_ img: CGImage) -> Data {
        NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!
    }

    private func makePasteboard() -> NSPasteboard {
        let pb = NSPasteboard(name: NSPasteboard.Name("MacDrawTests-\(UUID().uuidString)"))
        pb.clearContents()
        addTeardownBlock { pb.releaseGlobally() }
        return pb
    }

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: canvas.convert(NSPoint(x: x, y: y), to: nil),
                           modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func drawLine(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) {
        canvas.tool = .line
        canvas.mouseDown(with: mouse(.leftMouseDown, a.0, a.1))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, b.0, b.1))
        canvas.mouseUp(with: mouse(.leftMouseUp, b.0, b.1))
    }

    private var exported: CGImage { canvas.flattenedImage()! }

    /// Colour of the exported drawing at a point, as 0–255 RGB.
    private func color(at x: CGFloat, _ y: CGFloat) -> [Int] {
        let img = exported
        let w = img.width, h = img.height
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = pixels(ctx)
        let o = Int(y * scale) * ctx.bytesPerRow + Int(x * scale) * 4
        return [Int(px[o]), Int(px[o + 1]), Int(px[o + 2])]
    }

    private func isRed(_ c: [Int]) -> Bool { c[0] > 200 && c[1] < 60 && c[2] < 60 }
    private func isDark(_ c: [Int]) -> Bool { c.allSatisfy { $0 < 100 } }

    // MARK: Sizes

    func testOneImagePixelIsOneScreenPixel() {
        XCTAssertEqual(ImageImport.pointSize(pixelWidth: 400, pixelHeight: 300, scale: 2),
                       CGSize(width: 200, height: 150))
        XCTAssertEqual(ImageImport.pointSize(pixelWidth: 400, pixelHeight: 300, scale: 1),
                       CGSize(width: 400, height: 300))
    }

    func testHugePicturesAreShrunk() {
        XCTAssertEqual(ImageImport.pointSize(pixelWidth: 40000, pixelHeight: 100, scale: 1),
                       CGSize(width: 8000, height: 20))
    }

    // MARK: Pasteboard

    func testReadsImageDataFromThePasteboard() throws {
        let pb = makePasteboard()
        pb.setData(png(redImage(30, 20)), forType: .png)
        XCTAssertTrue(ImageImport.canRead(pb))
        let img = try XCTUnwrap(ImageImport.image(from: pb))
        XCTAssertEqual(img.width, Int(30 * scale))
        XCTAssertEqual(img.height, Int(20 * scale))
    }

    func testReadsAnImageFileFromThePasteboard() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("picture.png")
        try png(redImage(40, 10)).write(to: url)

        let pb = makePasteboard()
        pb.writeObjects([url as NSURL])
        XCTAssertTrue(ImageImport.canRead(pb))
        let img = try XCTUnwrap(ImageImport.image(from: pb))
        XCTAssertEqual(img.width, Int(40 * scale))
        XCTAssertEqual(ImageImport.load(url)?.height, Int(10 * scale))
    }

    func testTextIsNotAPicture() {
        let pb = makePasteboard()
        pb.setString("hello", forType: .string)
        XCTAssertFalse(ImageImport.canRead(pb))
        XCTAssertNil(ImageImport.image(from: pb))
        XCTAssertFalse(canvas.pasteImage(from: pb))
        XCTAssertEqual(canvas.changeCount, 0)
    }

    // MARK: Canvas

    func testPasteOnAnEmptyCanvasMakesThePageThePictureAndUndoes() {
        let img = redImage(80, 60)
        canvas.placeImage(img, replacing: false)
        XCTAssertTrue(canvas.hasContent)
        XCTAssertEqual(exported.width, img.width)
        XCTAssertEqual(exported.height, img.height)
        XCTAssertTrue(isRed(color(at: 40, 30)))

        canvas.undo()
        XCTAssertFalse(canvas.hasContent)
        XCTAssertEqual(exported.width, Int(200 * scale))
    }

    func testPastingFromThePasteboardPlacesThePicture() {
        let pb = makePasteboard()
        pb.setData(png(redImage(50, 40)), forType: .png)
        XCTAssertTrue(canvas.pasteImage(from: pb))
        XCTAssertEqual(exported.width, Int(50 * scale))
        XCTAssertTrue(isRed(color(at: 25, 20)))
    }

    func testABigPictureGrowsThePage() {
        canvas.placeImage(redImage(400, 300), replacing: false)
        XCTAssertEqual(exported.width, Int(400 * scale))
        XCTAssertEqual(exported.height, Int(300 * scale))
        XCTAssertTrue(isRed(color(at: 390, 290)), "the far corner is there too")
    }

    func testPasteOntoADrawingKeepsIt() {
        drawLine((20, 100), (180, 100))
        canvas.placeImage(redImage(80, 60), replacing: false)
        XCTAssertEqual(exported.width, Int(200 * scale), "the page doesn't shrink to the picture")
        XCTAssertTrue(isDark(color(at: 100, 100)), "the line is still there")
        XCTAssertTrue(isRed(color(at: 40, 30)))
    }

    func testPasteOntoADrawingGrowsThePageToFitBoth() {
        drawLine((20, 100), (180, 100))
        canvas.placeImage(redImage(300, 50), replacing: false)
        XCTAssertEqual(exported.width, Int(300 * scale))
        XCTAssertEqual(exported.height, Int(150 * scale))
        XCTAssertTrue(isDark(color(at: 100, 100)))
    }

    func testOpenReplacesTheDrawingInOneUndoStep() {
        drawLine((20, 100), (180, 100))
        canvas.placeImage(redImage(80, 60), replacing: true)
        XCTAssertEqual(exported.width, Int(80 * scale))
        XCTAssertEqual(exported.height, Int(60 * scale))
        XCTAssertTrue(isRed(color(at: 40, 30)))

        canvas.undo()
        XCTAssertEqual(exported.width, Int(200 * scale))
        XCTAssertTrue(isDark(color(at: 100, 100)), "the line is back")
        XCTAssertTrue(canvas.canUndo)
    }

    func testDrawingOnAPictureCanBeUndoneSeparately() {
        canvas.placeImage(redImage(200, 150), replacing: false)
        drawLine((20, 100), (180, 100))
        XCTAssertTrue(isDark(color(at: 100, 100)))
        canvas.undo()
        XCTAssertTrue(isRed(color(at: 100, 100)))
    }

    // MARK: In the window

    func testAPictureBiggerThanTheWindowZoomsToFit() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        let canvas = CanvasView()
        let scrollView = CanvasScrollView(canvas: canvas)
        scrollView.scrollerStyle = .overlay
        window.contentView = scrollView
        scrollView.tile()
        window.layoutIfNeeded()
        canvas.viewportChanged()
        let s = window.backingScaleFactor

        let w = Int(2400 * s), h = Int(1800 * s)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        canvas.placeImage(ctx.makeImage()!, replacing: false)

        XCTAssertEqual(canvas.pageRect.size, CGSize(width: 2400, height: 1800))
        XCTAssertLessThan(scrollView.magnification, 1)
        let fit = min(scrollView.contentView.frame.width / 2400, scrollView.contentView.frame.height / 1800)
        XCTAssertEqual(scrollView.magnification, fit, accuracy: 0.01)
    }
}
