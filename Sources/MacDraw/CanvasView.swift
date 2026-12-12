import AppKit

/// The drawing surface. Items are drawn into an offscreen bitmap as they are made; the bitmap is
/// rebuilt from the list of items on undo, resize or a change of screen resolution.
final class CanvasView: NSView, NSTextViewDelegate, NSMenuItemValidation {
    /// Tool, colour, size or tool options changed.
    var onStateChange: (() -> Void)?
    /// The drawing changed (item added, undo, redo, clear, crop).
    var onContentChange: (() -> Void)?

    var tool: Tool = .pen {
        didSet {
            if tool != oldValue { finishPendingWork() }
            if tool.isReturnTarget { lastDrawingTool = tool }
            stateChanged()
        }
    }
    private(set) var lastDrawingTool: Tool = .pen

    var color: NSColor = .black {
        didSet {
            updateEditorStyle()
            stateChanged()
        }
    }

    var sizes: [Tool: CGFloat] = Dictionary(uniqueKeysWithValues: Tool.allCases.map { ($0, $0.defaultSize) }) {
        didSet { stateChanged() }
    }

    var currentSize: CGFloat {
        get { sizes[tool] ?? tool.defaultSize }
        set { sizes[tool] = min(max(newValue, 1), 200) }
    }

    var penTip: PenTip = .round { didSet { stateChanged() } }
    var pencilKind: PencilKind = .graphite { didSet { stateChanged() } }

    static let opacityRange: ClosedRange<CGFloat> = 0.05...1

    /// How solid new paint is, for the tools where `usesOpacity`: 0.05 (faint) to 1 (solid).
    var opacity: CGFloat = 1 {
        didSet {
            opacity = min(max(opacity, Self.opacityRange.lowerBound), Self.opacityRange.upperBound)
            updateEditorStyle()
            stateChanged()
        }
    }

    static let flowRange: ClosedRange<CGFloat> = 0.05...1

    /// How much paint the tools that `usesFlow` lay down in one pass: below 1, going back over a spot
    /// during a stroke builds it up, up to the opacity.
    var flow: CGFloat = 1 {
        didSet {
            flow = min(max(flow, Self.flowRange.lowerBound), Self.flowRange.upperBound)
            stateChanged()
        }
    }

    var shapeKind: ShapeKind = .rectangle { didSet { stateChanged() } }
    var fillStyle: FillStyle = .outline { didSet { stateChanged() } }
    var arrowHeads: ArrowHeads = .end { didSet { stateChanged() } }
    var fillTolerance: FillTolerance = .medium { didSet { stateChanged() } }
    /// How much freehand strokes are steadied. Takes effect from the next stroke.
    var smoothing: Smoothing = .off { didSet { stateChanged() } }
    var textStyle: TextStyle = .standard {
        didSet {
            updateEditorStyle()
            stateChanged()
        }
    }

    /// Goes up on every change to the drawing; used to tell whether it has been saved.
    private(set) var changeCount = 0

    var canUndo: Bool { !isBusy && (!items.isEmpty || textEditor != nil) }
    var canRedo: Bool { !isBusy && !redoItems.isEmpty }

    /// True if anything has been drawn since the last clear.
    var hasContent: Bool {
        for item in items.reversed() {
            switch item {
            case .clear: return false
            case .stroke(let s) where s.tool == .eraser: continue
            case .crop: continue
            default: return true
            }
        }
        return false
    }

    /// Size of the drawing after a crop. Nil means the drawing is the whole view.
    private var pageSize: CGSize? {
        for item in items.reversed() {
            switch item {
            case .clear: return nil
            case .crop(let r): return r.size
            case .image(let i): return i.pageSize
            default: continue
            }
        }
        return nil
    }

    /// What the window shows at 100% zoom: the drawing's size until it is cropped.
    private var viewportSize: CGSize {
        if let clip = enclosingScrollView?.contentView, clip.frame.width > 0, clip.frame.height > 0 {
            return clip.frame.size
        }
        return bounds.size
    }

    /// The part of the view that is the drawing.
    var pageRect: CGRect {
        CGRect(origin: .zero, size: pageSize ?? viewportSize)
    }

    /// Where drawing may land in the bitmap: the page after a crop, or all of it before one.
    private var drawableRect: CGRect {
        pageSize.map { CGRect(origin: .zero, size: $0) } ?? CGRect(origin: .zero, size: bitmapSize)
    }

    private var items: [CanvasItem] = []
    private var redoItems: [CanvasItem] = []
    private var current: Stroke?
    /// Set while a mouse/pen button is held for a freehand tool; the tool that press draws with.
    private var activeTool: Tool?
    /// The pen's last sample, before smoothing.
    private var lastSample: StrokePoint?
    private var smoother = StrokeSmoother(.off)
    private var sprayTimer: Timer?

    /// Line, arrow, shape and crop drags.
    private var dragStart: CGPoint?
    private var previewShape: ShapeItem?
    private var previewDirty = CGRect.null
    private var cropRect: CGRect?

    private var textEditor: TextEditorView?
    var isEditingText: Bool { textEditor != nil }

    private var isBusy: Bool { current != nil || dragStart != nil }

    /// Space is held: dragging scrolls the view instead of drawing.
    private(set) var isSpacePanning = false
    /// Where a space-drag started, in window points, and the scroll position then.
    private var panStart: (location: CGPoint, origin: CGPoint)?

    private var bitmap: CGContext?
    private var bitmapSize: CGSize = .zero // in points
    private var bitmapScale: CGFloat = 0

    /// A see-through stroke is drawn here at full strength while it's being made, and laid over the
    /// bitmap at its opacity, so its overlapping pieces don't build up. Merged into the bitmap at the end.
    private var strokeLayer: CGContext?
    private var strokeLayerDirty = CGRect.null

    private var eraserTip = false
    private var buttonErasing = false
    private var brushCursor = NSCursor.crosshair

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var srgbColor: CGColor {
        (color.usingColorSpace(.sRGB) ?? .black).cgColor
    }

    /// Gives keyboard focus to the text being typed, or else the canvas.
    func takeFocus() {
        window?.makeFirstResponder(textEditor ?? self)
    }

    // MARK: - Bitmap

    private func ensureBitmap() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        // Only the page needs pixels: zoomed out, the view is far bigger than the drawing.
        let need = pageRect.size
        let fits = need.width <= bitmapSize.width && need.height <= bitmapSize.height
        if bitmap != nil && scale == bitmapScale && fits { return }

        // Never shrink, so making the window smaller never loses drawing. Grow with some slack so a
        // live window resize doesn't rebuild on every pixel.
        let sameScale = bitmap != nil && scale == bitmapScale
        let slack: CGFloat = sameScale ? 200 : 0
        let target = CGSize(
            width: need.width > bitmapSize.width ? need.width + slack : bitmapSize.width,
            height: need.height > bitmapSize.height ? need.height + slack : bitmapSize.height)

        let pw = max(1, Int((target.width * scale).rounded(.up)))
        let ph = max(1, Int((target.height * scale).rounded(.up)))
        guard let ctx = Self.makeContext(pixelWidth: pw, pixelHeight: ph, scale: scale) else { return }

        bitmap = ctx
        bitmapScale = scale
        bitmapSize = CGSize(width: CGFloat(pw) / scale, height: CGFloat(ph) / scale)
        replay()
    }

    /// A clear bitmap with the same top-left, y-down point coordinates as this (flipped) view.
    private static func makeContext(pixelWidth pw: Int, pixelHeight ph: Int, scale: CGFloat) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        return ctx
    }

    /// Starts a fresh stroke layer the size of the bitmap.
    private func makeStrokeLayer() -> CGContext? {
        guard let bmp = bitmap else { return nil }
        strokeLayer = Self.makeContext(pixelWidth: bmp.width, pixelHeight: bmp.height, scale: bitmapScale)
        strokeLayerDirty = .null
        return strokeLayer
    }

    /// Draws a whole-bitmap-sized image (a snapshot of the bitmap or stroke layer) into a y-down context.
    private func drawBitmapImage(_ img: CGImage, in ctx: CGContext, alpha: CGFloat = 1) {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: bitmapSize.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .none
        ctx.setAlpha(alpha)
        ctx.draw(img, in: CGRect(origin: .zero, size: bitmapSize))
        ctx.restoreGState()
    }

    private func replay() {
        guard let ctx = bitmap else { return }
        let all = CGRect(origin: .zero, size: bitmapSize)
        ctx.clear(all)
        var clip = all
        for item in items {
            switch item {
            case .clear:
                ctx.clear(all)
                clip = all
            case .crop(let r):
                applyCrop(r, in: ctx)
                clip = CGRect(origin: .zero, size: r.size)
            case .image(let i):
                if i.replacesDrawing { ctx.clear(all) }
                clip = CGRect(origin: .zero, size: i.pageSize)
                render(item, in: ctx, clip: clip)
            default:
                render(item, in: ctx, clip: clip)
            }
        }
        if let c = current {
            if c.needsLayer, let layer = makeStrokeLayer() {
                clipped(layer) { BrushRenderer.render(c.solid, in: layer, finished: false) }
                strokeLayerDirty = c.bounds
            } else {
                strokeLayer = nil
                clipped(ctx) { BrushRenderer.render(c, in: ctx, finished: false) }
            }
        }
    }

    @discardableResult
    private func render(_ item: CanvasItem, in ctx: CGContext, clip: CGRect) -> CGRect {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: clip)
        switch item {
        case .stroke(let s):
            BrushRenderer.render(s, in: ctx, finished: true)
            return .null
        case .shape(let s): return ShapeRenderer.render(s, in: ctx)
        case .text(let t): return TextRenderer.render(t, in: ctx)
        case .fill(let f): return FloodFill.render(f, in: ctx)
        case .image(let i): return ImageRenderer.render(i, in: ctx)
        case .crop, .clear: return .null
        }
    }

    /// Runs `body` with drawing limited to the page.
    private func clipped<T>(_ ctx: CGContext, _ body: () -> T) -> T {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: drawableRect)
        return body()
    }

    /// Keeps only `r`, moved to the top left.
    private func applyCrop(_ r: CGRect, in ctx: CGContext) {
        let all = CGRect(origin: .zero, size: bitmapSize)
        let s = bitmapScale
        let px = CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s).integral
        let piece = ctx.makeImage()?.cropping(to: px)
        ctx.clear(all)
        guard let piece else { return }
        let w = CGFloat(piece.width) / s, h = CGFloat(piece.height) / s
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(piece, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }

    override func draw(_ dirtyRect: NSRect) {
        // From the macOS 14 SDK views no longer clip to their bounds, and dirtyRect and the bitmap
        // (grown with slack) can reach past them, painting white over the toolbars. Clip ourselves.
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clip(to: bounds)
        NSColor.white.setFill()
        dirtyRect.intersection(bounds).fill()
        ensureBitmap()
        if let bmp = bitmap, let img = bmp.makeImage() {
            drawBitmapImage(img, in: ctx)
        }
        if let layer = strokeLayer, let c = current, let img = layer.makeImage() {
            drawBitmapImage(img, in: ctx, alpha: c.opacity)
        }

        // After a crop, or zoomed out, grey out the area beyond the drawing.
        let page = pageRect
        if pageSize != nil || page.size != bounds.size {
            ctx.saveGState()
            ctx.addRect(bounds)
            ctx.addRect(page)
            ctx.setFillColor(NSColor(white: 0.8, alpha: 1).cgColor)
            ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor(white: 0.6, alpha: 1).cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(page.insetBy(dx: -0.5, dy: -0.5))
            ctx.restoreGState()
        }

        if let s = previewShape {
            ctx.saveGState()
            ctx.clip(to: pageRect)
            ShapeRenderer.render(s, in: ctx)
            ctx.restoreGState()
        }

        if let r = cropRect {
            ctx.saveGState()
            ctx.addRect(pageRect)
            ctx.addRect(r)
            ctx.setFillColor(NSColor(white: 0, alpha: 0.3).cgColor)
            ctx.fillPath(using: .evenOdd)
            dashedBox(r.insetBy(dx: 0.5, dy: 0.5), in: ctx)
            ctx.restoreGState()
        }

        if let tv = textEditor {
            dashedBox(tv.frame.insetBy(dx: -3, dy: -2), in: ctx)
        }
    }

    private func dashedBox(_ r: CGRect, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.stroke(r)
        ctx.setStrokeColor(NSColor(white: 0.25, alpha: 1).cgColor)
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.stroke(r)
        ctx.restoreGState()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
        updateCursor()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        registerForDraggedTypes([.fileURL, .png, .tiff])
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        if let win = window {
            // Space's key-up goes elsewhere if the window loses focus mid-pan: stop panning then.
            NotificationCenter.default.addObserver(self, selector: #selector(stopSpacePanning),
                                                   name: NSWindow.didResignKeyNotification, object: win)
        }
        updateCursor()
    }

    // MARK: - Zoom and scroll

    /// The window was resized, or the view zoomed or scrolled.
    func viewportChanged() {
        updateDocumentSize()
        updateCursor()
    }

    /// Sizes the view to the page, or to what's showing if that is bigger (zoomed out), so the
    /// scroll view can scroll over the page and the page sits top left.
    func updateDocumentSize() {
        guard let clip = enclosingScrollView?.contentView else { return }
        let page = pageRect.size
        let visible = clip.bounds.size
        let size = CGSize(width: max(page.width, visible.width), height: max(page.height, visible.height))
        if frame.size != size {
            setFrameSize(size)
            needsDisplay = true
        }
    }

    @objc private func stopSpacePanning() {
        guard isSpacePanning || panStart != nil else { return }
        isSpacePanning = false
        panStart = nil
        updateCursor()
    }

    private func beginPan(_ e: NSEvent) {
        guard let clip = enclosingScrollView?.contentView else { return }
        panStart = (e.locationInWindow, clip.bounds.origin)
        NSCursor.closedHand.set()
    }

    private func continuePan(_ e: NSEvent) {
        guard let start = panStart, let scroll = enclosingScrollView else { return }
        let clip = scroll.contentView
        let m = scroll.magnification
        // Window points are y-up; the clip view is y-down and counts drawing points.
        let dx = e.locationInWindow.x - start.location.x
        let dy = e.locationInWindow.y - start.location.y
        let origin = CGPoint(x: start.origin.x - dx / m, y: start.origin.y + dy / m)
        let r = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size))
        clip.scroll(to: r.origin)
        scroll.reflectScrolledClipView(clip)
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

    override func mouseDown(with e: NSEvent) {
        // A click while typing finishes the text and does nothing else.
        if textEditor != nil {
            commitText()
            return
        }
        window?.makeFirstResponder(self)
        if isSpacePanning {
            beginPan(e)
            return
        }
        let p = location(e)
        if eraserTip || buttonErasing {
            beginPress(e, tool: .eraser)
            return
        }
        // ⌥-click picks a colour with any tool.
        if e.modifierFlags.contains(.option) && tool != .crop {
            pickColor(at: p, thenReturn: tool == .eyedropper)
            return
        }
        switch tool {
        case .pen, .pencil, .eraser, .spray: beginPress(e, tool: tool)
        case .line, .arrow, .shape: beginShape(at: p)
        case .crop: beginCrop(at: p)
        case .fill: floodFill(at: p)
        case .eyedropper: pickColor(at: p, thenReturn: true)
        case .text: beginText(at: p)
        }
    }

    override func mouseDragged(with e: NSEvent) {
        if panStart != nil {
            continuePan(e)
        } else if activeTool != nil {
            addSample(e)
        } else if previewShape != nil {
            updateShape(e)
        } else if let start = dragStart, tool == .crop {
            updateCrop(from: start, to: location(e))
        }
    }

    override func mouseUp(with e: NSEvent) {
        if panStart != nil {
            continuePan(e)
            panStart = nil
            updateCursor()
        } else if activeTool != nil {
            endPress()
        } else if previewShape != nil {
            updateShape(e)
            commitShape()
        } else if dragStart != nil, tool == .crop {
            commitCrop()
        }
    }

    // Pen barrel buttons arrive as right / middle clicks: hold one to erase, whatever the tool.
    override func rightMouseDown(with e: NSEvent) { beginButtonErase(e) }
    override func rightMouseDragged(with e: NSEvent) { addSample(e) }
    override func rightMouseUp(with e: NSEvent) { endButtonErase() }
    override func otherMouseDown(with e: NSEvent) { beginButtonErase(e) }
    override func otherMouseDragged(with e: NSEvent) { addSample(e) }
    override func otherMouseUp(with e: NSEvent) { endButtonErase() }

    private func beginButtonErase(_ e: NSEvent) {
        commitText()
        cancelDrag()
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

    private func dirty(_ r: CGRect) {
        guard !r.isNull else { return }
        setNeedsDisplay(r.intersection(bounds))
    }

    /// Draws an item into the bitmap and adds it to the undo list.
    private func commit(_ item: CanvasItem) {
        ensureBitmap()
        if let ctx = bitmap {
            dirty(render(item, in: ctx, clip: drawableRect))
        }
        items.append(item)
        redoItems.removeAll()
        changeCount += 1
        onContentChange?()
    }

    // MARK: Freehand (pen, pencil, eraser, spray)

    private func beginPress(_ e: NSEvent, tool t: Tool) {
        if current != nil { endStroke() }
        activeTool = t
        addSample(e)
        if t == .spray { startSprayTimer() }
    }

    private func addSample(_ e: NSEvent) {
        guard activeTool != nil else { return }
        let p = pressure(e)
        // Pen lifted off the surface while a barrel button is still held: stop drawing until it
        // touches down again. This keeps "hold button to erase" from erasing while hovering.
        if isTablet(e) && p <= 0 {
            endStroke()
            lastSample = nil
            return
        }
        add(StrokePoint(location: location(e), pressure: p))
    }

    private func add(_ pt: StrokePoint) {
        guard let t = activeTool else { return }
        lastSample = pt
        ensureBitmap()
        guard let ctx = bitmap else { return }

        if let s = current {
            let pt = smoother.add(pt)
            if t != .spray, let last = s.points.last,
               hypot(last.location.x - pt.location.x, last.location.y - pt.location.y) < 0.4 {
                return
            }
            s.points.append(pt)
            drawLive(s, index: s.points.count - 1, into: ctx)
        } else {
            let s = Stroke(tool: t, color: srgbColor, size: sizes[t] ?? t.defaultSize,
                           seed: UInt64.random(in: 0...UInt64.max), opacity: t.usesOpacity ? opacity : 1,
                           flow: t.usesFlow ? flow : 1, penTip: penTip, pencilKind: pencilKind)
            smoother = StrokeSmoother(smoothing)
            s.points.append(smoother.add(pt))
            current = s
            strokeLayer = nil
            if s.needsLayer { _ = makeStrokeLayer() }
            drawLive(s, index: 0, into: ctx)
        }
    }

    /// Draws the piece of the live stroke that point `index` adds: into the stroke layer if it's
    /// see-through, otherwise straight into the bitmap.
    private func drawLive(_ s: Stroke, index: Int, into ctx: CGContext) {
        let target = strokeLayer ?? ctx
        let r = clipped(target) { BrushRenderer.renderSegment(s, index: index, in: target) }
        if strokeLayer != nil { strokeLayerDirty = strokeLayerDirty.union(r) }
        dirty(r)
    }

    /// Keeps spraying while the pen is held still.
    private func startSprayTimer() {
        sprayTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self, self.activeTool == .spray, self.current != nil, let last = self.lastSample else { return }
            self.add(last)
        }
        RunLoop.main.add(timer, forMode: .common)
        sprayTimer = timer
    }

    private func endPress() {
        sprayTimer?.invalidate()
        sprayTimer = nil
        endStroke()
        activeTool = nil
        lastSample = nil
    }

    private func endStroke() {
        guard let s = current else { return }
        // Smoothing lags behind the pen: finish the stroke where the pen lifted.
        if let raw = lastSample, let ctx = bitmap {
            for pt in smoother.finish(to: raw) {
                s.points.append(pt)
                drawLive(s, index: s.points.count - 1, into: ctx)
            }
        }
        current = nil
        if let ctx = bitmap {
            if let layer = strokeLayer {
                let r = clipped(layer) { BrushRenderer.renderEnd(s, in: layer) }
                if let img = layer.makeImage() { drawBitmapImage(img, in: ctx, alpha: s.opacity) }
                dirty(strokeLayerDirty.union(r))
            } else {
                dirty(clipped(ctx) { BrushRenderer.renderEnd(s, in: ctx) })
            }
        }
        strokeLayer = nil
        strokeLayerDirty = .null
        items.append(.stroke(s))
        redoItems.removeAll()
        changeCount += 1
        onContentChange?()
    }

    // MARK: Line, arrow, shapes

    private func beginShape(at p: CGPoint) {
        let kind: ShapeKind
        switch tool {
        case .line: kind = .line
        case .arrow: kind = .arrow
        default: kind = shapeKind
        }
        dragStart = p
        previewShape = ShapeItem(kind: kind, start: p, end: p, color: srgbColor, width: currentSize,
                                 fillStyle: fillStyle, arrowHeads: arrowHeads, opacity: opacity)
        previewDirty = .null
    }

    private func updateShape(_ e: NSEvent) {
        guard var s = previewShape, let start = dragStart else { return }
        s.end = constrained(from: start, to: location(e), kind: s.kind, shift: e.modifierFlags.contains(.shift))
        previewShape = s
        let r = ShapeRenderer.bounds(s)
        dirty(r.union(previewDirty))
        previewDirty = r
    }

    private func commitShape() {
        guard let s = previewShape else { return }
        previewShape = nil
        dragStart = nil
        dirty(previewDirty)
        previewDirty = .null
        guard hypot(s.end.x - s.start.x, s.end.y - s.start.y) >= 2 else { return }
        commit(.shape(s))
    }

    /// ⇧ snaps lines to 45° steps and makes shapes square.
    private func constrained(from a: CGPoint, to b: CGPoint, kind: ShapeKind, shift: Bool) -> CGPoint {
        guard shift else { return b }
        let dx = b.x - a.x, dy = b.y - a.y
        if kind == .line || kind == .arrow {
            let len = hypot(dx, dy)
            let step = CGFloat.pi / 4
            let angle = (atan2(dy, dx) / step).rounded() * step
            return CGPoint(x: a.x + cos(angle) * len, y: a.y + sin(angle) * len)
        }
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: a.x + (dx < 0 ? -side : side), y: a.y + (dy < 0 ? -side : side))
    }

    /// Esc during a drag, or a change of tool.
    private func cancelDrag() {
        guard dragStart != nil || previewShape != nil || cropRect != nil else { return }
        dragStart = nil
        previewShape = nil
        previewDirty = .null
        cropRect = nil
        needsDisplay = true
    }

    // MARK: Crop

    private func beginCrop(at p: CGPoint) {
        dragStart = p
        cropRect = nil
    }

    private func updateCrop(from a: CGPoint, to b: CGPoint) {
        let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            .intersection(pageRect)
        cropRect = r.isNull ? nil : r
        needsDisplay = true
    }

    private func commitCrop() {
        let r = cropRect.map { $0.integral.intersection(pageRect.integral) }
        cropRect = nil
        dragStart = nil
        needsDisplay = true
        guard let r, !r.isNull, r.width >= 4, r.height >= 4 else { return }
        items.append(.crop(r))
        redoItems.removeAll()
        contentReplaced()
        tool = lastDrawingTool
    }

    // MARK: Fill and eye dropper

    private func floodFill(at p: CGPoint) {
        ensureBitmap()
        guard let ctx = bitmap, pageRect.contains(p) else { return }
        let s = bitmapScale
        let sx = Int(p.x * s), sy = Int(p.y * s)

        // Filling with the colour that's already there does nothing.
        if let seed = FloodFill.pixel(in: ctx, x: sx, y: sy), let c = color.usingColorSpace(.sRGB) {
            func near(_ v: UInt8, _ f: CGFloat) -> Bool { abs(Int(v) - Int((f * 255).rounded())) <= 1 }
            if near(seed.r, c.redComponent) && near(seed.g, c.greenComponent) && near(seed.b, c.blueComponent) {
                return
            }
        }

        let page = pageRect.intersection(CGRect(origin: .zero, size: bitmapSize))
        let limit = CGRect(x: page.minX * s, y: page.minY * s, width: page.width * s, height: page.height * s)
        guard let m = FloodFill.mask(in: ctx, seedX: sx, seedY: sy, limit: limit,
                                     tolerance: fillTolerance.value) else { return }
        let rect = CGRect(x: m.pixelRect.minX / s, y: m.pixelRect.minY / s,
                          width: m.pixelRect.width / s, height: m.pixelRect.height / s)
        commit(.fill(FillItem(mask: m.image, rect: rect, color: srgbColor.copy(alpha: opacity) ?? srgbColor)))
    }

    private func pickColor(at p: CGPoint, thenReturn: Bool) {
        ensureBitmap()
        guard let ctx = bitmap, pageRect.contains(p),
              let px = FloodFill.pixel(in: ctx, x: Int(p.x * bitmapScale), y: Int(p.y * bitmapScale))
        else { return }
        color = NSColor(srgbRed: CGFloat(px.r) / 255, green: CGFloat(px.g) / 255, blue: CGFloat(px.b) / 255, alpha: 1)
        if thenReturn { tool = lastDrawingTool }
    }

    // MARK: Text

    private func beginText(at p: CGPoint) {
        let tv = TextEditorView(frame: NSRect(origin: p, size: NSSize(width: 6, height: 20)))
        tv.onCommit = { [weak self] in self?.commitText() }
        tv.onCancel = { [weak self] in self?.cancelText() }
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.isHorizontallyResizable = true
        tv.isVerticallyResizable = true
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.heightTracksTextView = false
        let huge = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.containerSize = huge
        tv.maxSize = huge
        tv.delegate = self
        textEditor = tv
        addSubview(tv)
        updateEditorStyle()
        window?.makeFirstResponder(tv)
        onStateChange?()
    }

    private func updateEditorStyle() {
        guard let tv = textEditor else { return }
        let font = textStyle.font
        tv.font = font
        let ink = color.withAlphaComponent(opacity)
        tv.textColor = ink
        tv.insertionPointColor = color
        tv.typingAttributes = [.font: font, .foregroundColor: ink]
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        tv.minSize = NSSize(width: 6, height: ceil(lineHeight))
        tv.sizeToFit()
        needsDisplay = true
    }

    func textDidChange(_ notification: Notification) {
        textEditor?.sizeToFit()
        needsDisplay = true
    }

    /// Turns the text being typed into part of the drawing.
    func commitText() {
        guard let tv = textEditor else { return }
        let string = tv.string
        let origin = tv.frame.origin
        removeEditor()
        guard !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        commit(.text(TextItem(string: string, style: textStyle, color: srgbColor.copy(alpha: opacity) ?? srgbColor,
                              origin: origin)))
    }

    private func cancelText() {
        removeEditor()
    }

    private func removeEditor() {
        guard let tv = textEditor else { return }
        textEditor = nil
        let hadFocus = window?.firstResponder === tv
        tv.removeFromSuperview()
        if hadFocus { window?.makeFirstResponder(self) }
        needsDisplay = true
        onStateChange?()
    }

    private func finishPendingWork() {
        commitText()
        cancelDrag()
    }

    // MARK: - Keyboard (tablet express keys send these)

    /// Key codes of the digit row, 0 to 9, for reading ⇧-digits whatever the keyboard layout.
    static let digitKeyCodes: [UInt16] = [29, 18, 19, 20, 21, 23, 22, 26, 28, 25]

    override func keyDown(with e: NSEvent) {
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty, let key = e.charactersIgnoringModifiers?.lowercased() else {
            super.keyDown(with: e)
            return
        }
        if e.modifierFlags.contains(.shift), let digit = Self.digitKeyCodes.firstIndex(of: e.keyCode) {
            // As with opacity: ⇧1 is 10% flow, … ⇧9 is 90%, ⇧0 is full.
            flow = digit == 0 ? 1 : CGFloat(digit) / 10
            return
        }
        if e.keyCode == 53 { // Esc
            cancelDrag()
            return
        }
        if e.keyCode == 49 { // Space: hold and drag to scroll
            if !isSpacePanning && !isBusy {
                isSpacePanning = true
                updateCursor()
            }
            return
        }
        switch key {
        case "e": toggleEraser()
        case "x": swapPenPencil()
        case "[": adjustSize(smaller: true)
        case "]": adjustSize(smaller: false)
        case "1", "2", "3", "4", "5", "6", "7", "8", "9", "0":
            // As in other paint programs: 1 is 10% opacity, … 9 is 90%, 0 is solid.
            opacity = key == "0" ? 1 : CGFloat(Int(key) ?? 10) / 10
        default:
            if let t = Tool.allCases.first(where: { $0.shortcut == key }) {
                tool = t
            } else {
                super.keyDown(with: e)
            }
        }
    }

    override func keyUp(with e: NSEvent) {
        if e.keyCode == 49 {
            isSpacePanning = false
            if panStart == nil { updateCursor() }
            return
        }
        super.keyUp(with: e)
    }

    // MARK: - Actions

    func toggleEraser() {
        tool = (tool == .eraser) ? lastDrawingTool : .eraser
    }

    func swapPenPencil() {
        tool = (tool == .pen) ? .pencil : .pen
    }

    func adjustSize(smaller: Bool) {
        if tool == .text {
            let s = textStyle.size
            textStyle.size = min(max(smaller ? min(s - 1, s / 1.2) : max(s + 1, s * 1.2), 6), 300).rounded()
            return
        }
        let s = currentSize
        currentSize = smaller ? min(s - 1, s / 1.25) : max(s + 1, s * 1.25)
    }

    func undo() {
        // Undo while typing throws the text away.
        if textEditor != nil {
            cancelText()
            return
        }
        guard !isBusy, let last = items.popLast() else { NSSound.beep(); return }
        redoItems.append(last)
        contentReplaced()
    }

    func redo() {
        guard !isBusy, textEditor == nil, let next = redoItems.popLast() else { NSSound.beep(); return }
        items.append(next)
        contentReplaced()
    }

    func clearCanvas() {
        cancelText()
        guard !isBusy, hasContent || pageSize != nil else { return }
        items.append(.clear)
        redoItems.removeAll()
        contentReplaced()
    }

    // MARK: - Pictures

    /// Puts a picture at the top left. On top of the drawing, growing the page to fit it if
    /// needed; or, with `replacing`, as a new drawing the size of the picture. One undo step.
    func placeImage(_ image: CGImage, replacing: Bool) {
        finishPendingWork()
        guard !isBusy else { NSSound.beep(); return }
        ensureBitmap()
        let size = ImageImport.pointSize(pixelWidth: image.width, pixelHeight: image.height,
                                         scale: bitmapScale)
        let page: CGSize
        if replacing || !hasContent {
            page = size
        } else {
            let current = pageRect.size
            page = CGSize(width: max(current.width, size.width), height: max(current.height, size.height))
        }
        items.append(.image(ImageItem(image: image, rect: CGRect(origin: .zero, size: size),
                                      pageSize: page, replacesDrawing: replacing)))
        redoItems.removeAll()
        contentReplaced()
        showWholePage()
    }

    /// Pastes or drops the picture on `pb`. False if there isn't one.
    @discardableResult
    func pasteImage(from pb: NSPasteboard) -> Bool {
        guard let image = ImageImport.image(from: pb) else { return false }
        placeImage(image, replacing: false)
        return true
    }

    /// Edit > Paste (⌘V) when the canvas, not a text box, has the keyboard.
    @objc func paste(_ sender: Any?) {
        if !pasteImage(from: .general) { NSSound.beep() }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(paste(_:)) {
            return !isBusy && ImageImport.canRead(.general)
        }
        return true
    }

    /// Zooms out to fit a page bigger than the window, otherwise scrolls to its top left.
    private func showWholePage() {
        guard let scroll = enclosingScrollView as? CanvasScrollView else { return }
        let visible = scroll.contentView.bounds.size
        if pageRect.width > visible.width || pageRect.height > visible.height {
            scroll.zoomToFit()
        } else {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    // MARK: Drag and drop

    /// Drops from this app (the toolbar's drawing thumbnail) are ignored.
    private func acceptsDrop(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingSource == nil && !isBusy && textEditor == nil
            && ImageImport.canRead(sender.draggingPasteboard)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        acceptsDrop(sender) ? .copy : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        acceptsDrop(sender) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard acceptsDrop(sender) else { return false }
        return pasteImage(from: sender.draggingPasteboard)
    }

    private func contentReplaced() {
        changeCount += 1
        updateDocumentSize()
        ensureBitmap()
        replay()
        needsDisplay = true
        onContentChange?()
    }

    // MARK: - Export

    /// The drawing (the cropped page, or the visible view) flattened onto white, at full screen resolution.
    func flattenedImage() -> CGImage? {
        ensureBitmap()
        guard let bmp = bitmap, let img = bmp.makeImage() else { return nil }
        let page = pageRect.size
        let w = min(img.width, max(1, Int((page.width * bitmapScale).rounded())))
        let h = min(img.height, max(1, Int((page.height * bitmapScale).rounded())))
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
        commitText()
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

    private func updateCursor() {
        let t = hoverTool
        if isSpacePanning {
            brushCursor = .openHand
        } else {
            switch t {
            case .pen, .pencil, .eraser, .spray: brushCursor = brushOutline(for: t)
            case .line, .arrow, .shape, .crop: brushCursor = .crosshair
            case .text: brushCursor = .iBeam
            case .fill: brushCursor = Icons.fillCursor
            case .eyedropper: brushCursor = Icons.eyedropperCursor
            }
        }
        window?.invalidateCursorRects(for: self)
        if let win = window, win.isKeyWindow,
           bounds.contains(convert(win.mouseLocationOutsideOfEventStream, from: nil)) {
            brushCursor.set()
        }
    }

    /// An outline of the brush at its full-pressure size.
    private func brushOutline(for t: Tool) -> NSCursor {
        let w = BrushRenderer.width(tool: t, size: sizes[t] ?? t.defaultSize, pressure: 1)
        // Drawn at the size the brush appears on screen, zoom included.
        let zoom = enclosingScrollView?.magnification ?? 1
        let d = min(max(w * zoom, 4), 160)
        let side = (d + 4).rounded(.up)
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let circle = NSBezierPath(ovalIn: NSRect(x: (side - d) / 2, y: (side - d) / 2, width: d, height: d))
            if t == .eraser {
                NSColor(srgbRed: 1, green: 0.4, blue: 0.5, alpha: 0.25).setFill()
                circle.fill()
            }
            if t == .spray {
                circle.setLineDash([3, 2], count: 2, phase: 0)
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
        return NSCursor(image: img, hotSpot: NSPoint(x: side / 2, y: side / 2))
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: brushCursor)
    }
}

/// The box you type into with the Text tool. Esc cancels, ⌘Return finishes.
final class TextEditorView: NSTextView {
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with e: NSEvent) {
        if e.keyCode == 53 {
            onCancel?()
            return
        }
        if (e.keyCode == 36 || e.keyCode == 76) && e.modifierFlags.contains(.command) {
            onCommit?()
            return
        }
        super.keyDown(with: e)
    }
}
