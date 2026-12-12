import AppKit

/// Holds the canvas so it can be zoomed (pinch, ⌘+ / ⌘−) and scrolled (two fingers, or space-drag
/// on the canvas). The canvas keeps working in drawing points; the scroll view does the scaling.
final class CanvasScrollView: NSScrollView {
    /// The steps ⌘+ and ⌘− move through.
    static let zoomLevels: [CGFloat] = [0.1, 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 8, 16]

    let canvas: CanvasView
    /// The zoom changed.
    var onZoomChange: (() -> Void)?
    private var lastMagnification: CGFloat = 1

    init(canvas: CanvasView) {
        self.canvas = canvas
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        contentView = FlippedClipView()
        hasHorizontalScroller = true
        hasVerticalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = Self.zoomLevels.first!
        maxMagnification = Self.zoomLevels.last!
        drawsBackground = true
        backgroundColor = NSColor(white: 0.8, alpha: 1)
        documentView = canvas

        let clip = contentView
        clip.postsFrameChangedNotifications = true
        clip.postsBoundsChangedNotifications = true
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(viewportChanged),
                       name: NSView.frameDidChangeNotification, object: clip)
        nc.addObserver(self, selector: #selector(viewportChanged),
                       name: NSView.boundsDidChangeNotification, object: clip)
        canvas.viewportChanged()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// The next step up or down from `m`, stopping at the ends.
    static func nextZoomLevel(from m: CGFloat, up: Bool) -> CGFloat {
        if up {
            return zoomLevels.first(where: { $0 > m + 0.001 }) ?? zoomLevels.last!
        }
        return zoomLevels.last(where: { $0 < m - 0.001 }) ?? zoomLevels.first!
    }

    func zoomIn() { zoom(to: Self.nextZoomLevel(from: magnification, up: true)) }
    func zoomOut() { zoom(to: Self.nextZoomLevel(from: magnification, up: false)) }
    func actualSize() { zoom(to: 1) }

    /// Makes the whole page fill the window.
    func zoomToFit() {
        let page = canvas.pageRect
        let clip = contentView.frame.size
        guard page.width > 0, page.height > 0, clip.width > 0, clip.height > 0 else { return }
        let m = min(clip.width / page.width, clip.height / page.height)
        magnification = min(max(m, minMagnification), maxMagnification)
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
        viewportChanged()
    }

    /// Zooms about the middle of what's showing.
    func zoom(to m: CGFloat) {
        let visible = contentView.documentVisibleRect
        setMagnification(min(max(m, minMagnification), maxMagnification),
                         centeredAt: CGPoint(x: visible.midX, y: visible.midY))
        viewportChanged()
    }

    @objc private func viewportChanged() {
        canvas.viewportChanged()
        if magnification != lastMagnification {
            lastMagnification = magnification
            onZoomChange?()
        }
    }
}

/// Keeps the drawing pinned to the top left, matching the canvas's y-down coordinates.
final class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
