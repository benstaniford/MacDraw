import CoreGraphics

/// A piece of the drawing lifted with the Select tool and put down again: one undo step.
struct MoveItem {
    /// The lifted pixels.
    let image: CGImage
    /// Where they were lifted from, in points. Left clear.
    let source: CGRect
    /// Where they were put down, possibly scaled. Nil if they were deleted.
    let destination: CGRect?
}

/// The part of the drawing the Select tool has lifted. It floats over the drawing, which shows a
/// hole where it came from, until it is dropped.
struct FloatingSelection {
    let image: CGImage
    let source: CGRect
    /// Where it is now.
    var rect: CGRect

    /// Nothing to record if it is dropped where it was, at the size it was.
    var isUnchanged: Bool { rect == source }
}

/// The eight grab handles around a selection.
enum SelectionHandle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    /// Where the handle sits on `r` (y-down).
    func point(on r: CGRect) -> CGPoint {
        switch self {
        case .topLeft: return CGPoint(x: r.minX, y: r.minY)
        case .top: return CGPoint(x: r.midX, y: r.minY)
        case .topRight: return CGPoint(x: r.maxX, y: r.minY)
        case .right: return CGPoint(x: r.maxX, y: r.midY)
        case .bottomRight: return CGPoint(x: r.maxX, y: r.maxY)
        case .bottom: return CGPoint(x: r.midX, y: r.maxY)
        case .bottomLeft: return CGPoint(x: r.minX, y: r.maxY)
        case .left: return CGPoint(x: r.minX, y: r.midY)
        }
    }

    var isCorner: Bool { [.topLeft, .topRight, .bottomRight, .bottomLeft].contains(self) }
    private var movesLeft: Bool { [.topLeft, .left, .bottomLeft].contains(self) }
    private var movesRight: Bool { [.topRight, .right, .bottomRight].contains(self) }
    private var movesTop: Bool { [.topLeft, .top, .topRight].contains(self) }
    private var movesBottom: Bool { [.bottomLeft, .bottom, .bottomRight].contains(self) }

    /// The handle within `radius` of `p`, if any; corners win where handles overlap.
    static func hit(_ p: CGPoint, on r: CGRect, radius: CGFloat) -> SelectionHandle? {
        let order: [SelectionHandle] = [.topLeft, .topRight, .bottomRight, .bottomLeft, .top, .right, .bottom, .left]
        return order.first { h in
            let c = h.point(on: r)
            return abs(p.x - c.x) <= radius && abs(p.y - c.y) <= radius
        }
    }

    /// `r` with this handle dragged to `p`, at least one point a side, in whole points. The edges
    /// the handle doesn't move stay put. With `keepAspect`, a corner scales evenly.
    func resize(_ r: CGRect, to p: CGPoint, keepAspect: Bool) -> CGRect {
        var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        if movesLeft { minX = min(p.x, maxX - 1) }
        if movesRight { maxX = max(p.x, minX + 1) }
        if movesTop { minY = min(p.y, maxY - 1) }
        if movesBottom { maxY = max(p.y, minY + 1) }

        if keepAspect && isCorner && r.width > 0 && r.height > 0 {
            let s = max((maxX - minX) / r.width, (maxY - minY) / r.height)
            let w = r.width * s, h = r.height * s
            if movesLeft { minX = maxX - w } else { maxX = minX + w }
            if movesTop { minY = maxY - h } else { maxY = minY + h }
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).integral
    }
}

enum SelectionRenderer {
    /// Clears where the piece came from and draws it where it went.
    static func render(_ m: MoveItem, in ctx: CGContext) -> CGRect {
        ctx.clear(m.source)
        guard let d = m.destination else { return m.source }
        draw(m.image, in: d, ctx: ctx)
        return m.source.union(d)
    }

    /// Draws lifted pixels into `rect` of a y-down context, scaling smoothly if the size changed.
    static func draw(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        let scale = ctx.ctm.a
        let sameSize = abs(rect.width * scale - CGFloat(image.width)) < 0.5
            && abs(rect.height * abs(ctx.ctm.d) - CGFloat(image.height)) < 0.5
        ctx.interpolationQuality = sameSize ? .none : .high
        ctx.setBlendMode(.normal)
        ctx.draw(image, in: rect)
    }
}
