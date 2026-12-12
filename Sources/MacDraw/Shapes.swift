import AppKit

enum ShapeKind: Int, CaseIterable {
    case line = 0, arrow, rectangle, roundedRect, terminator, ellipse, diamond, parallelogram,
         document, cylinder, hexagon, triangle

    /// The kinds offered by the Shapes tool (line and arrow have their own tools).
    static let pickable: [ShapeKind] = [.rectangle, .roundedRect, .terminator, .ellipse, .diamond,
                                        .parallelogram, .document, .cylinder, .hexagon, .triangle]

    var name: String {
        switch self {
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .rectangle: return "Rectangle"
        case .roundedRect: return "Rounded Rectangle"
        case .terminator: return "Terminator"
        case .ellipse: return "Ellipse"
        case .diamond: return "Diamond"
        case .parallelogram: return "Parallelogram"
        case .document: return "Document"
        case .cylinder: return "Cylinder"
        case .hexagon: return "Hexagon"
        case .triangle: return "Triangle"
        }
    }

    /// What the shape means in a flowchart.
    var meaning: String? {
        switch self {
        case .rectangle: return "Process"
        case .roundedRect: return "Alternate process"
        case .terminator: return "Start / end"
        case .ellipse: return "Connector"
        case .diamond: return "Decision"
        case .parallelogram: return "Input / output"
        case .document: return "Document"
        case .cylinder: return "Database"
        case .hexagon: return "Preparation"
        default: return nil
        }
    }
}

enum FillStyle: Int, CaseIterable {
    case outline = 0, filled, outlineOnWhite

    var name: String {
        switch self {
        case .outline: return "Outline"
        case .filled: return "Filled"
        case .outlineOnWhite: return "Outline on white"
        }
    }
}

enum ArrowHeads: Int, CaseIterable {
    case end = 0, both

    var name: String {
        switch self {
        case .end: return "One head"
        case .both: return "Both ends"
        }
    }
}

struct ShapeItem: Equatable {
    var kind: ShapeKind
    var start: CGPoint
    var end: CGPoint
    var color: CGColor
    var width: CGFloat
    var fillStyle: FillStyle
    var arrowHeads: ArrowHeads
    var opacity: CGFloat = 1

    var rect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }
}

struct TextStyle: Equatable {
    var family: String
    var size: CGFloat
    var bold: Bool
    var italic: Bool

    static let standard = TextStyle(family: "Helvetica", size: 24, bold: false, italic: false)

    var font: NSFont {
        let fm = NSFontManager.shared
        var traits: NSFontTraitMask = []
        if bold { traits.insert(.boldFontMask) }
        if italic { traits.insert(.italicFontMask) }
        if let f = fm.font(withFamily: family, traits: traits, weight: bold ? 9 : 5, size: size) {
            return f
        }
        let plain = fm.font(withFamily: family, traits: [], weight: 5, size: size) ?? NSFont.systemFont(ofSize: size)
        return fm.convert(plain, toHaveTrait: traits)
    }
}

struct TextItem: Equatable {
    var string: String
    var style: TextStyle
    var color: CGColor
    /// Top left of the first line, in view points.
    var origin: CGPoint
}

/// A flood fill, stored as the mask it made so it replays the same at any bitmap size or scale.
final class FillItem {
    let mask: CGImage
    let rect: CGRect // in points
    let color: CGColor

    init(mask: CGImage, rect: CGRect, color: CGColor) {
        self.mask = mask
        self.rect = rect
        self.color = color
    }
}

// MARK: - Shapes

enum ShapeRenderer {
    private static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func polygon(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: pts)
        p.closeSubpath()
        return p
    }

    /// The outline (filled and stroked) and any extra lines that are only stroked.
    static func paths(_ kind: ShapeKind, in r: CGRect) -> (outline: CGPath, detail: CGPath?) {
        let minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        let midX = r.midX, midY = r.midY, w = r.width, h = r.height

        switch kind {
        case .line, .arrow, .rectangle:
            return (CGPath(rect: r, transform: nil), nil)

        case .roundedRect:
            let rad = min(w, h) * 0.18
            return (CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil), nil)

        case .terminator:
            let rad = min(w, h) * 0.4999
            return (CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil), nil)

        case .ellipse:
            return (CGPath(ellipseIn: r, transform: nil), nil)

        case .diamond:
            return (polygon([pt(midX, minY), pt(maxX, midY), pt(midX, maxY), pt(minX, midY)]), nil)

        case .parallelogram:
            let o = min(w * 0.22, h)
            return (polygon([pt(minX + o, minY), pt(maxX, minY), pt(maxX - o, maxY), pt(minX, maxY)]), nil)

        case .hexagon:
            let o = min(w * 0.22, h * 0.6)
            return (polygon([pt(minX + o, minY), pt(maxX - o, minY), pt(maxX, midY),
                             pt(maxX - o, maxY), pt(minX + o, maxY), pt(minX, midY)]), nil)

        case .triangle:
            return (polygon([pt(midX, minY), pt(maxX, maxY), pt(minX, maxY)]), nil)

        case .document:
            // Square top, wavy bottom.
            let a = h * 0.1
            let y0 = maxY - a
            let p = CGMutablePath()
            p.move(to: pt(minX, minY))
            p.addLine(to: pt(maxX, minY))
            p.addLine(to: pt(maxX, y0))
            p.addCurve(to: pt(minX, y0), control1: pt(maxX - w / 3, y0 - 2 * a), control2: pt(minX + w / 3, y0 + 2 * a))
            p.closeSubpath()
            return (p, nil)

        case .cylinder:
            let rx = w / 2
            let ry = min(h * 0.12, w * 0.3)
            let k: CGFloat = 0.5523 // Bézier circle constant
            let top = minY, bot = maxY
            let p = CGMutablePath()
            p.move(to: pt(minX, top + ry))
            p.addLine(to: pt(minX, bot - ry))
            p.addCurve(to: pt(midX, bot), control1: pt(minX, bot - ry + k * ry), control2: pt(midX - k * rx, bot))
            p.addCurve(to: pt(maxX, bot - ry), control1: pt(midX + k * rx, bot), control2: pt(maxX, bot - ry + k * ry))
            p.addLine(to: pt(maxX, top + ry))
            p.addCurve(to: pt(midX, top), control1: pt(maxX, top + ry - k * ry), control2: pt(midX + k * rx, top))
            p.addCurve(to: pt(minX, top + ry), control1: pt(midX - k * rx, top), control2: pt(minX, top + ry - k * ry))
            p.closeSubpath()
            // Front half of the top ellipse.
            let d = CGMutablePath()
            d.move(to: pt(minX, top + ry))
            d.addCurve(to: pt(midX, top + 2 * ry), control1: pt(minX, top + ry + k * ry), control2: pt(midX - k * rx, top + 2 * ry))
            d.addCurve(to: pt(maxX, top + ry), control1: pt(midX + k * rx, top + 2 * ry), control2: pt(maxX, top + ry + k * ry))
            return (p, d)
        }
    }

    /// The shaft of a line or arrow and its arrowheads.
    private static func lineParts(_ s: ShapeItem) -> (from: CGPoint, to: CGPoint, heads: [CGPath]) {
        let a = s.start, b = s.end
        guard s.kind == .arrow else { return (a, b, []) }
        let dx = b.x - a.x, dy = b.y - a.y
        let len = hypot(dx, dy)
        guard len > 0.5 else { return (a, b, []) }
        let ux = dx / len, uy = dy / len
        let both = s.arrowHeads == .both
        let head = min(max(10, s.width * 4), len / (both ? 2.2 : 1.1))
        let half = head * 0.5

        // A triangle with its point at p, pointing along (dirX, dirY). Returns it and the middle of its base.
        func tip(at p: CGPoint, dirX: CGFloat, dirY: CGFloat) -> (CGPath, CGPoint) {
            let base = CGPoint(x: p.x - dirX * head, y: p.y - dirY * head)
            return (polygon([p,
                             CGPoint(x: base.x - dirY * half, y: base.y + dirX * half),
                             CGPoint(x: base.x + dirY * half, y: base.y - dirX * half)]), base)
        }

        // The shaft stops at the base of each head so its round cap can't poke out of the point.
        var heads: [CGPath] = []
        let (endHead, to) = tip(at: b, dirX: ux, dirY: uy)
        heads.append(endHead)
        var from = a
        if both {
            let (startHead, base) = tip(at: a, dirX: -ux, dirY: -uy)
            heads.append(startHead)
            from = base
        }
        return (from, to, heads)
    }

    /// The area a shape can touch, including line width, mitres and arrowheads.
    static func bounds(_ s: ShapeItem) -> CGRect {
        let pad: CGFloat
        switch s.kind {
        case .line, .arrow: pad = max(10, s.width * 4) + s.width + 2
        default: pad = s.width * 5 + 2
        }
        return s.rect.insetBy(dx: -pad, dy: -pad)
    }

    @discardableResult
    static func render(_ s: ShapeItem, in ctx: CGContext) -> CGRect {
        let r = bounds(s)
        ctx.withOpacity(s.opacity, in: r) { draw(s, in: ctx) }
        return r
    }

    private static func draw(_ s: ShapeItem, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setBlendMode(.normal)
        ctx.setStrokeColor(s.color)
        ctx.setFillColor(s.color)
        ctx.setLineWidth(s.width)

        switch s.kind {
        case .line, .arrow:
            let parts = lineParts(s)
            ctx.setLineCap(.round)
            ctx.move(to: parts.from)
            ctx.addLine(to: parts.to)
            ctx.strokePath()
            for h in parts.heads {
                ctx.addPath(h)
                ctx.fillPath()
            }
        default:
            let (outline, detail) = paths(s.kind, in: s.rect)
            ctx.setLineJoin(.miter)
            ctx.setMiterLimit(10)
            switch s.fillStyle {
            case .outline:
                break
            case .filled:
                ctx.addPath(outline)
                ctx.fillPath()
            case .outlineOnWhite:
                ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                ctx.addPath(outline)
                ctx.fillPath()
            }
            ctx.addPath(outline)
            ctx.strokePath()
            if let d = detail {
                ctx.addPath(d)
                ctx.strokePath()
            }
        }
    }
}

// MARK: - Text

enum TextRenderer {
    static func attributed(_ t: TextItem) -> NSAttributedString {
        NSAttributedString(string: t.string, attributes: [
            .font: t.style.font,
            .foregroundColor: NSColor(cgColor: t.color) ?? NSColor.black,
        ])
    }

    private static let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    /// The box the text is laid out in, in y-down points.
    static func frame(_ t: TextItem) -> CGRect {
        let size = attributed(t).boundingRect(with: NSSize(width: 100_000, height: 100_000), options: options).size
        return CGRect(origin: t.origin, size: CGSize(width: ceil(size.width) + 2, height: ceil(size.height) + 2))
    }

    /// Draws into a y-down context (the canvas bitmap). Returns the area touched.
    @discardableResult
    static func render(_ t: TextItem, in ctx: CGContext) -> CGRect {
        let s = attributed(t)
        let rect = frame(t)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        s.draw(with: rect, options: options)
        NSGraphicsContext.restoreGraphicsState()
        return rect.insetBy(dx: -4, dy: -4)
    }
}
