import AppKit

/// The units a ruler can be labelled in.
enum LengthUnit: Int, CaseIterable {
    case mm = 0, cm, m, km

    var symbol: String {
        switch self {
        case .mm: return "mm"
        case .cm: return "cm"
        case .m: return "m"
        case .km: return "km"
        }
    }

    var metres: Double {
        switch self {
        case .mm: return 0.001
        case .cm: return 0.01
        case .m: return 1
        case .km: return 1000
        }
    }
}

/// A distance marked on the drawing: a double-headed arrow between two bars, with its real length.
struct RulerItem: Equatable {
    var start: CGPoint
    var end: CGPoint
    var color: CGColor
    var width: CGFloat
    var opacity: CGFloat = 1
    /// The real length. 0 until it is known, and then there is no label.
    var metres: Double = 0
    var unit: LengthUnit
    /// Later rulers get their suggested distance from this one.
    var setsScale = false

    /// On the drawing, in points.
    var length: CGFloat { hypot(end.x - start.x, end.y - start.y) }

    var metresPerPoint: Double? {
        length > 0 && metres > 0 ? metres / Double(length) : nil
    }

    var label: String? {
        metres > 0 ? "\(RulerFormat.string(metres / unit.metres)) \(unit.symbol)" : nil
    }

    /// With its distance worked out from the scale, to a sensible number of figures.
    func measured(metresPerPoint scale: Double) -> RulerItem {
        var r = self
        r.metres = RulerFormat.rounded(Double(length) * scale / unit.metres) * unit.metres
        return r
    }
}

enum RulerFormat {
    /// To 3 significant figures: a measurement off a photo is no better than that.
    static func rounded(_ v: Double) -> Double {
        guard v > 0, v.isFinite else { return 0 }
        let step = pow(10, floor(log10(v)) - 2)
        return (v / step).rounded() * step
    }

    /// Plain decimal, without trailing zeros. Ten figures keeps what was typed and drops binary noise.
    static func string(_ v: Double) -> String {
        guard v > 0, v.isFinite else { return "0" }
        let decimals = max(0, 9 - Int(floor(log10(v))))
        var s = String(format: "%.\(decimals)f", v)
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        return s
    }

    /// A typed distance, or nil if it isn't a number above zero.
    static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: locale.decimalSeparator ?? ".", with: ".")
        guard s.allSatisfy({ "0123456789.".contains($0) }), let v = Double(s), v > 0, v.isFinite else { return nil }
        return v
    }
}

enum RulerRenderer {
    /// How far the bar at each end reaches either side of the line.
    static func barReach(_ r: RulerItem) -> CGFloat { max(10, r.width * 4) }

    /// The direction of the line. A ruler with no length points right.
    private static func direction(_ r: RulerItem) -> CGVector {
        let len = r.length
        guard len > 0 else { return CGVector(dx: 1, dy: 0) }
        return CGVector(dx: (r.end.x - r.start.x) / len, dy: (r.end.y - r.start.y) / len)
    }

    private static func text(_ r: RulerItem) -> TextItem? {
        r.label.map {
            TextItem(string: $0, style: TextStyle(family: "Helvetica", size: 12 + r.width * 3, bold: true, italic: false),
                     color: r.color, origin: .zero)
        }
    }

    private static func padding(_ t: TextItem) -> CGSize {
        CGSize(width: t.style.size * 0.35, height: t.style.size * 0.12)
    }

    /// Where the label's plate goes: over the middle of the line, or beside it if the line is too
    /// short to show around it. Nil without a label.
    static func plateRect(_ r: RulerItem) -> CGRect? {
        text(r).map { plateRect(r, text: $0) }
    }

    private static func plateRect(_ r: RulerItem, text t: TextItem) -> CGRect {
        let pad = padding(t)
        let label = TextRenderer.frame(t).size
        let w = label.width + 2 * pad.width, h = label.height + 2 * pad.height
        let u = direction(r)
        var c = CGPoint(x: (r.start.x + r.end.x) / 2, y: (r.start.y + r.end.y) / 2)

        // How much of the line the plate would hide, and what its arrowheads need.
        let hidden = min(w / max(abs(u.dx), 0.001), h / max(abs(u.dy), 0.001))
        let heads = 2 * max(10, r.width * 4)
        if r.length < hidden + heads + 8 {
            // Above the line, or to the right of an upright one.
            var n = CGVector(dx: u.dy, dy: -u.dx)
            if n.dy > 0.001 || (abs(n.dy) <= 0.001 && n.dx < 0) { n = CGVector(dx: -n.dx, dy: -n.dy) }
            let away = barReach(r) + 4 + (abs(n.dx) * w + abs(n.dy) * h) / 2
            c.x += n.dx * away
            c.y += n.dy * away
        }
        return CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
    }

    /// Everything drawing it can touch.
    static func bounds(_ r: RulerItem) -> CGRect {
        let pad = barReach(r) + r.width + 2
        let line = CGRect(x: min(r.start.x, r.end.x), y: min(r.start.y, r.end.y),
                          width: abs(r.end.x - r.start.x), height: abs(r.end.y - r.start.y))
            .insetBy(dx: -pad, dy: -pad)
        guard let plate = plateRect(r) else { return line }
        return line.union(plate.insetBy(dx: -4, dy: -4))
    }

    /// White behind dark ink, near-black behind light ink.
    static func plateColor(for ink: CGColor) -> CGColor {
        let c = NSColor(cgColor: ink)?.usingColorSpace(.sRGB) ?? .black
        let light = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
        return light > 0.6 ? CGColor(srgbRed: 0.1, green: 0.1, blue: 0.1, alpha: 1)
            : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    }

    @discardableResult
    static func render(_ r: RulerItem, in ctx: CGContext) -> CGRect {
        let area = bounds(r)
        ctx.withOpacity(r.opacity, in: area) { draw(r, in: ctx) }
        return area
    }

    private static func draw(_ r: RulerItem, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ShapeRenderer.render(ShapeItem(kind: .arrow, start: r.start, end: r.end, color: r.color, width: r.width,
                                       fillStyle: .outline, arrowHeads: .both), in: ctx)
        let u = direction(r), reach = barReach(r)
        ctx.setStrokeColor(r.color)
        ctx.setLineWidth(r.width)
        ctx.setLineCap(.butt)
        for p in [r.start, r.end] {
            ctx.move(to: CGPoint(x: p.x - u.dy * reach, y: p.y + u.dx * reach))
            ctx.addLine(to: CGPoint(x: p.x + u.dy * reach, y: p.y - u.dx * reach))
        }
        ctx.strokePath()

        guard var t = text(r) else { return }
        let plate = plateRect(r, text: t), pad = padding(t)
        let corner = min(plate.width, plate.height) * 0.2
        ctx.setFillColor(plateColor(for: r.color))
        ctx.addPath(CGPath(roundedRect: plate, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.fillPath()
        t.origin = CGPoint(x: plate.minX + pad.width, y: plate.minY + pad.height)
        TextRenderer.render(t, in: ctx)
    }
}
