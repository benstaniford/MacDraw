import AppKit

/// The last shape, text or ruler placed, which can still be moved, resized and restyled until the next
/// action turns it into pixels.
enum EditableItem: Equatable {
    case shape(ShapeItem)
    case text(TextItem)
    case ruler(RulerItem)

    var canvasItem: CanvasItem {
        switch self {
        case .shape(let s): return .shape(s)
        case .text(let t): return .text(t)
        case .ruler(let r): return .ruler(r)
        }
    }

    init?(_ item: CanvasItem) {
        switch item {
        case .shape(let s): self = .shape(s)
        case .text(let t): self = .text(t)
        case .ruler(let r): self = .ruler(r)
        default: return nil
        }
    }

    /// The two ends of a line, arrow or ruler; nil for anything else.
    var lineEnds: (start: CGPoint, end: CGPoint)? {
        switch self {
        case .shape(let s): return s.kind == .line || s.kind == .arrow ? (s.start, s.end) : nil
        case .ruler(let r): return (r.start, r.end)
        case .text: return nil
        }
    }

    /// The box around it, in points.
    var frame: CGRect {
        switch self {
        case .shape(let s): return s.rect
        case .text(let t): return TextRenderer.frame(t)
        case .ruler(let r): return RulerRenderer.bounds(r)
        }
    }

    /// Everything drawing it can touch.
    var bounds: CGRect {
        switch self {
        case .shape(let s): return ShapeRenderer.bounds(s)
        case .text(let t): return TextRenderer.frame(t).insetBy(dx: -4, dy: -4)
        case .ruler(let r): return RulerRenderer.bounds(r)
        }
    }

    @discardableResult
    func render(in ctx: CGContext) -> CGRect {
        switch self {
        case .shape(let s): return ShapeRenderer.render(s, in: ctx)
        case .text(let t): return TextRenderer.render(t, in: ctx)
        case .ruler(let r): return RulerRenderer.render(r, in: ctx)
        }
    }

    /// The grab handles: the two ends of a line, arrow or ruler, the eight around a shape, none on text.
    var handles: [(LiveHandle, CGPoint)] {
        if let ends = lineEnds { return [(.start, ends.start), (.end, ends.end)] }
        guard case .shape(let s) = self else { return [] }
        return SelectionHandle.allCases.map { (.box($0), $0.point(on: s.rect)) }
    }

    /// The handle within `radius` of `p`, if any.
    func handle(at p: CGPoint, radius: CGFloat) -> LiveHandle? {
        let hs = handles
        // Corners first, where handles overlap on a small shape.
        let order = hs.filter { if case .box(let h) = $0.0 { return h.isCorner }; return true }
            + hs.filter { if case .box(let h) = $0.0 { return !h.isCorner }; return false }
        return order.first { abs(p.x - $0.1.x) <= radius && abs(p.y - $0.1.y) <= radius }?.0
    }

    /// True if `p` is on it: inside a shape or text box, near a line, or on a ruler's label.
    func contains(_ p: CGPoint, radius: CGFloat) -> Bool {
        if let ends = lineEnds {
            let width: CGFloat
            switch self {
            case .shape(let s): width = s.width
            case .ruler(let r):
                if RulerRenderer.plateRect(r)?.contains(p) == true { return true }
                width = r.width
            case .text: width = 0
            }
            return Self.distance(from: p, toSegment: ends.start, ends.end) <= max(width / 2, radius) + 1
        }
        return frame.insetBy(dx: -radius, dy: -radius).contains(p)
    }

    func moved(dx: CGFloat, dy: CGFloat) -> EditableItem {
        switch self {
        case .shape(var s):
            s.start.x += dx; s.start.y += dy
            s.end.x += dx; s.end.y += dy
            return .shape(s)
        case .text(var t):
            t.origin.x += dx; t.origin.y += dy
            return .text(t)
        case .ruler(var r):
            r.start.x += dx; r.start.y += dy
            r.end.x += dx; r.end.y += dy
            return .ruler(r)
        }
    }

    /// With `handle` dragged to `p`. Text has no handles and is returned unchanged.
    func resized(_ handle: LiveHandle, to p: CGPoint, keepAspect: Bool) -> EditableItem {
        if case .ruler(var r) = self {
            if handle == .start { r.start = p } else if handle == .end { r.end = p }
            return .ruler(r)
        }
        guard case .shape(var s) = self else { return self }
        switch handle {
        case .start: s.start = p
        case .end: s.end = p
        case .box(let h):
            let r = h.resize(s.rect, to: p, keepAspect: keepAspect)
            s.start = r.origin
            s.end = CGPoint(x: r.maxX, y: r.maxY)
        }
        return .shape(s)
    }

    private static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / len2, 0), 1)
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// A grab handle on the live item.
enum LiveHandle: Equatable {
    /// One of the eight around a shape.
    case box(SelectionHandle)
    /// The ends of a line, arrow or ruler.
    case start, end
}

/// What an edit to the live item changed. Quick runs of the same kind (a slider being dragged)
/// make one undo step.
enum LiveEditKind {
    case drag, ink, width, fillStyle, shapeKind, arrowHeads, font, nudge, text, distance, unit
}

extension CanvasItem {
    /// The list with each `.edit` folded into the shape, text or ruler it changes.
    static func resolved(_ items: [CanvasItem]) -> [CanvasItem] {
        var out: [CanvasItem] = []
        out.reserveCapacity(items.count)
        for item in items {
            if case .edit(let e) = item {
                // Edits only ever follow the item they change.
                if let last = out.last, EditableItem(last) != nil { out[out.count - 1] = e.canvasItem }
            } else {
                out.append(item)
            }
        }
        return out
    }
}
