import AppKit

/// The drawing surface. Strokes are drawn into an offscreen bitmap as the pen moves; the bitmap is
/// rebuilt from the list of strokes on undo, resize or a change of screen resolution.
final class CanvasView: NSView {
    /// Tool, colour, size or eraser state changed.
    var onStateChange: (() -> Void)?
    /// The drawing changed (stroke finished, undo, redo, clear).
    var onContentChange: (() -> Void)?

    var tool: Tool = .pen {
        didSet {
            if tool != .eraser { lastDrawingTool = tool }
            stateChanged()
        }
    }
    private(set) var lastDrawingTool: Tool = .pen

    var color: NSColor = .black {
        didSet { stateChanged() }
    }

    var sizes: [Tool: CGFloat] = [
        .pen: Tool.pen.defaultSize,
        .pencil: Tool.pencil.defaultSize,
        .eraser: Tool.eraser.defaultSize,
    ] {
        didSet { stateChanged() }
    }

    var currentSize: CGFloat {
        get { sizes[tool] ?? tool.defaultSize }
        set { sizes[tool] = min(max(newValue, 1), 200) }
    }

    /// Goes up on every change to the drawing; used to tell whether it has been saved.
    private(set) var changeCount = 0

    var canUndo: Bool { current == nil && !items.isEmpty }
    var canRedo: Bool { current == nil && !redoItems.isEmpty }

    /// True if anything has been drawn since the last clear.
    var hasContent: Bool {
        for item in items.reversed() {
            switch item {
            case .clear: return false
            case .stroke(let s) where s.tool != .eraser: return true
            case .stroke: continue
            }
        }
        return false
    }

    private var items: [CanvasItem] = []
    private var redoItems: [CanvasItem] = []
    private var current: Stroke?
    /// Set while a mouse/pen button is held; the tool that press draws with.
    private var activeTool: Tool?

    private var bitmap: CGContext?
    private var bitmapSize: CGSize = .zero // in points
    private var bitmapScale: CGFloat = 0

    private var eraserTip = false
    private var buttonErasing = false
    private var brushCursor = NSCursor.crosshair

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Bitmap

    private func ensureBitmap() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let fits = bounds.width <= bitmapSize.width && bounds.height <= bitmapSize.height
        if bitmap != nil && scale == bitmapScale && fits { return }

        // Never shrink, so making the window smaller never loses drawing. Grow with some slack so a
        // live window resize doesn't rebuild on every pixel.
        let sameScale = bitmap != nil && scale == bitmapScale
        let slack: CGFloat = sameScale ? 200 : 0
        let target = CGSize(
            width: bounds.width > bitmapSize.width ? bounds.width + slack : bitmapSize.width,
            height: bounds.height > bitmapSize.height ? bounds.height + slack : bitmapSize.height)

        let pw = max(1, Int((target.width * scale).rounded(.up)))
        let ph = max(1, Int((target.height * scale).rounded(.up)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }

        // Same top-left, y-down point coordinates as this (flipped) view.
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        bitmap = ctx
        bitmapScale = scale
        bitmapSize = CGSize(width: CGFloat(pw) / scale, height: CGFloat(ph) / scale)
        replay()
    }

    private func replay() {
        guard let ctx = bitmap else { return }
        let all = CGRect(origin: .zero, size: bitmapSize)
        ctx.clear(all)
        for item in items {
            switch item {
            case .clear: ctx.clear(all)
            case .stroke(let s): BrushRenderer.render(s, in: ctx, finished: true)
            }
        }
        if let c = current {
            BrushRenderer.render(c, in: ctx, finished: false)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        dirtyRect.fill()
        ensureBitmap()
        guard let bmp = bitmap, let img = bmp.makeImage(),
              let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: bitmapSize.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .none
        ctx.draw(img, in: CGRect(origin: .zero, size: bitmapSize))
        ctx.restoreGState()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
        updateCursor()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateCursor()
    }

    // MARK: - Pen and mouse input

    private func location(_ e: NSEvent) -> CGPoint {
        convert(e.locationInWindow, from: nil)
    }

    private func isTablet(_ e: NSEvent) -> Bool {
        e.subtype == .tabletPoint
    }

    private func pressure(_ e: NSEvent) -> CGFloat {
        isTablet(e) ? CGFloat(e.pressure) : 1
    }

    private func beginPress(_ e: NSEvent, tool t: Tool) {
        if current != nil { endStroke() }
        activeTool = t
        addSample(e)
    }

    private func addSample(_ e: NSEvent) {
        guard let t = activeTool else { return }
        let p = pressure(e)
        // Pen lifted off the surface while a barrel button is still held: stop drawing until it
        // touches down again. This keeps "hold button to erase" from erasing while hovering.
        if isTablet(e) && p <= 0 {
            endStroke()
            return
        }
        let pt = StrokePoint(location: location(e), pressure: p)
        ensureBitmap()
        guard let ctx = bitmap else { return }

        if let s = current {
            if let last = s.points.last,
               hypot(last.location.x - pt.location.x, last.location.y - pt.location.y) < 0.4 {
                return
            }
            s.points.append(pt)
            dirty(BrushRenderer.renderSegment(s, index: s.points.count - 1, in: ctx))
        } else {
            let srgb = color.usingColorSpace(.sRGB) ?? .black
            let s = Stroke(tool: t, color: srgb.cgColor, size: sizes[t] ?? t.defaultSize,
                           seed: UInt64.random(in: 0...UInt64.max))
            s.points.append(pt)
            current = s
            dirty(BrushRenderer.renderSegment(s, index: 0, in: ctx))
        }
    }

    private func endPress() {
        endStroke()
        activeTool = nil
    }

    private func endStroke() {
        guard let s = current else { return }
        current = nil
        if let ctx = bitmap {
            dirty(BrushRenderer.renderEnd(s, in: ctx))
        }
        items.append(.stroke(s))
        redoItems.removeAll()
        changeCount += 1
        onContentChange?()
    }

    private func dirty(_ r: CGRect) {
        guard !r.isNull else { return }
        setNeedsDisplay(r.intersection(bounds))
    }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        beginPress(e, tool: (eraserTip || buttonErasing) ? .eraser : tool)
    }

    override func mouseDragged(with e: NSEvent) { addSample(e) }
    override func mouseUp(with e: NSEvent) { endPress() }

    // Pen barrel buttons arrive as right / middle clicks: hold one to erase.
    override func rightMouseDown(with e: NSEvent) { beginButtonErase(e) }
    override func rightMouseDragged(with e: NSEvent) { addSample(e) }
    override func rightMouseUp(with e: NSEvent) { endButtonErase() }
    override func otherMouseDown(with e: NSEvent) { beginButtonErase(e) }
    override func otherMouseDragged(with e: NSEvent) { addSample(e) }
    override func otherMouseUp(with e: NSEvent) { endButtonErase() }

    private func beginButtonErase(_ e: NSEvent) {
        window?.makeFirstResponder(self)
        buttonErasing = true
        updateCursor()
        beginPress(e, tool: .eraser)
    }

    private func endButtonErase() {
        endPress()
        buttonErasing = false
        updateCursor()
    }

    // No context menu on right click: that button is the eraser.
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    // Pens with a real eraser end report it on proximity.
    override func tabletProximity(with e: NSEvent) {
        let isEraser = e.isEnteringProximity && e.pointingDeviceType == .eraser
        if isEraser != eraserTip {
            eraserTip = isEraser
            updateCursor()
        }
    }

    // MARK: - Keyboard (tablet express keys send these)

    override func keyDown(with e: NSEvent) {
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty, let key = e.charactersIgnoringModifiers?.lowercased() else {
            super.keyDown(with: e)
            return
        }
        switch key {
        case "b": tool = .pen
        case "n": tool = .pencil
        case "e": toggleEraser()
        case "x": swapPenPencil()
        case "[": adjustSize(smaller: true)
        case "]": adjustSize(smaller: false)
        default: super.keyDown(with: e)
        }
    }

    // MARK: - Actions

    func toggleEraser() {
        tool = (tool == .eraser) ? lastDrawingTool : .eraser
    }

    func swapPenPencil() {
        tool = (tool == .pen) ? .pencil : .pen
    }

    func adjustSize(smaller: Bool) {
        let s = currentSize
        currentSize = smaller ? min(s - 1, s / 1.25) : max(s + 1, s * 1.25)
    }

    func undo() {
        guard current == nil, let last = items.popLast() else { NSSound.beep(); return }
        redoItems.append(last)
        contentReplaced()
    }

    func redo() {
        guard current == nil, let next = redoItems.popLast() else { NSSound.beep(); return }
        items.append(next)
        contentReplaced()
    }

    func clearCanvas() {
        guard current == nil, hasContent else { return }
        items.append(.clear)
        redoItems.removeAll()
        contentReplaced()
    }

    private func contentReplaced() {
        changeCount += 1
        replay()
        needsDisplay = true
        onContentChange?()
    }

    // MARK: - Export

    /// The visible drawing flattened onto white, at full screen resolution.
    func flattenedImage() -> CGImage? {
        ensureBitmap()
        guard let bmp = bitmap, let img = bmp.makeImage() else { return nil }
        let w = min(img.width, max(1, Int((bounds.width * bitmapScale).rounded())))
        let h = min(img.height, max(1, Int((bounds.height * bitmapScale).rounded())))
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        guard let crop = img.cropping(to: rect),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(rect)
        ctx.draw(crop, in: rect)
        return ctx.makeImage()
    }

    func pngData() -> Data? {
        guard let img = flattenedImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: img)
        let scale = bitmapScale > 0 ? bitmapScale : 1
        rep.size = NSSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: - Cursor

    private var hoverTool: Tool {
        (buttonErasing || eraserTip) ? .eraser : tool
    }

    private func stateChanged() {
        updateCursor()
        onStateChange?()
    }

    /// An outline of the brush at its full-pressure size.
    private func updateCursor() {
        let t = hoverTool
        let w = BrushRenderer.width(tool: t, size: sizes[t] ?? t.defaultSize, pressure: 1)
        let d = min(max(w, 4), 160)
        let side = (d + 4).rounded(.up)
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let circle = NSBezierPath(ovalIn: NSRect(x: (side - d) / 2, y: (side - d) / 2, width: d, height: d))
            if t == .eraser {
                NSColor(srgbRed: 1, green: 0.4, blue: 0.5, alpha: 0.25).setFill()
                circle.fill()
            }
            circle.lineWidth = 2.5
            NSColor.white.withAlphaComponent(0.9).setStroke()
            circle.stroke()
            circle.lineWidth = 1
            NSColor.black.withAlphaComponent(0.85).setStroke()
            circle.stroke()
            let dot = NSBezierPath(ovalIn: NSRect(x: side / 2 - 0.75, y: side / 2 - 0.75, width: 1.5, height: 1.5))
            NSColor.black.setFill()
            dot.fill()
            return true
        }
        brushCursor = NSCursor(image: img, hotSpot: NSPoint(x: side / 2, y: side / 2))
        window?.invalidateCursorRects(for: self)
        if let win = window, win.isKeyWindow,
           bounds.contains(convert(win.mouseLocationOutsideOfEventStream, from: nil)) {
            brushCursor.set()
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: brushCursor)
    }
}
