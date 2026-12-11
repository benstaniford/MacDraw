import AppKit

/// A thumbnail of the drawing that can be dragged into Teams, OneNote, Finder, etc.
/// The drag carries a PNG file URL plus PNG and TIFF image data, so each app picks what it likes.
final class DragTile: NSView, NSDraggingSource {
    weak var canvas: CanvasView?
    private var dragStarted = false
    private var cachedThumb: NSImage?

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "Drag your drawing into Teams, OneNote or Finder"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func refresh() {
        cachedThumb = nil
        needsDisplay = true
    }

    private func thumbnail() -> NSImage? {
        if let t = cachedThumb { return t }
        guard let cg = canvas?.flattenedImage() else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cachedThumb = img
        return img
    }

    private func fit(_ size: NSSize, in rect: NSRect) -> NSRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let s = min(rect.width / size.width, rect.height / size.height)
        let w = size.width * s, h = size.height * s
        return NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5)
        NSColor.white.setFill()
        path.fill()
        if let img = thumbnail() {
            img.draw(in: fit(img.size, in: r.insetBy(dx: 3, dy: 3)))
        }
        path.lineWidth = 1
        NSColor.separatorColor.setStroke()
        path.stroke()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        dragStarted = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragStarted, let canvas, let data = canvas.pngData() else { return }
        dragStarted = true

        let item = NSPasteboardItem()
        if let url = try? FileSaver.writeTemporary(data) {
            item.setString(url.absoluteString, forType: .fileURL)
        }
        item.setData(data, forType: .png)
        if let tiff = NSImage(data: data)?.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }

        let dragItem = NSDraggingItem(pasteboardWriter: item)
        let thumb = thumbnail() ?? NSImage(size: bounds.size)
        dragItem.setDraggingFrame(fit(thumb.size, in: bounds), contents: thumb)
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragStarted = false
    }
}
