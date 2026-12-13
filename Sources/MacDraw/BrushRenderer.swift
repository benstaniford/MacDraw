import CoreGraphics
import Foundation

/// Draws strokes into a CGContext. Strokes are drawn piece by piece as points arrive, and the
/// same code replays whole strokes, so a live stroke looks exactly like a replayed one.
///
/// Smoothing: each piece is a quadratic curve between the midpoints of neighbouring samples,
/// with the sample itself as the control point.
enum BrushRenderer {
    static func width(tool: Tool, size: CGFloat, pressure: CGFloat) -> CGFloat {
        let p = min(max(pressure, 0.02), 1)
        switch tool {
        case .pen: return max(0.6, size * (0.12 + 0.88 * pow(p, 0.7)))
        case .pencil: return max(0.5, size * (0.35 + 0.65 * p))
        case .eraser: return max(1, size * (0.4 + 0.6 * p))
        default: return size
        }
    }

    /// Width for a stroke, taking its pen tip or pencil medium into account. For a nib this is
    /// the length of the nib.
    static func width(for s: Stroke, pressure: CGFloat) -> CGFloat {
        let base = width(tool: s.tool, size: s.size, pressure: pressure)
        switch s.tool {
        case .pen where s.penTip != .round:
            let p = min(max(pressure, 0.02), 1)
            return max(1, s.size * 1.5 * (0.45 + 0.55 * p))
        case .pencil:
            switch s.pencilKind {
            case .graphite: return base
            case .charcoal: return base * 1.3
            case .chalk: return base * 1.4
            case .pastel: return base * 1.6
            }
        default:
            return base
        }
    }

    private struct Piece {
        var a: CGPoint, c: CGPoint, b: CGPoint
        var wa: CGFloat, wb: CGFloat
        var pa: CGFloat, pb: CGFloat
    }

    private static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    private static func piece(_ s: Stroke, index i: Int) -> Piece {
        let pts = s.points
        func w(_ k: Int) -> CGFloat { width(for: s, pressure: pts[k].pressure) }
        func p(_ k: Int) -> CGFloat { pts[k].pressure }

        if i == 0 {
            let q = pts[0].location
            return Piece(a: q, c: q, b: q, wa: w(0), wb: w(0), pa: p(0), pb: p(0))
        }
        if i == 1 {
            let a = pts[0].location
            let b = mid(a, pts[1].location)
            return Piece(a: a, c: mid(a, b), b: b,
                         wa: w(0), wb: (w(0) + w(1)) / 2,
                         pa: p(0), pb: (p(0) + p(1)) / 2)
        }
        let a = mid(pts[i - 2].location, pts[i - 1].location)
        let b = mid(pts[i - 1].location, pts[i].location)
        return Piece(a: a, c: pts[i - 1].location, b: b,
                     wa: (w(i - 2) + w(i - 1)) / 2, wb: (w(i - 1) + w(i)) / 2,
                     pa: (p(i - 2) + p(i - 1)) / 2, pb: (p(i - 1) + p(i)) / 2)
    }

    private static func endPiece(_ s: Stroke) -> Piece? {
        let n = s.points.count
        guard n >= 2 else { return nil }
        let pts = s.points
        func w(_ k: Int) -> CGFloat { width(for: s, pressure: pts[k].pressure) }
        let a = mid(pts[n - 2].location, pts[n - 1].location)
        let b = pts[n - 1].location
        return Piece(a: a, c: mid(a, b), b: b,
                     wa: (w(n - 2) + w(n - 1)) / 2, wb: w(n - 1),
                     pa: (pts[n - 2].pressure + pts[n - 1].pressure) / 2, pb: pts[n - 1].pressure)
    }

    /// Draws the part of the stroke that point `i` adds. Returns the area touched.
    @discardableResult
    static func renderSegment(_ s: Stroke, index i: Int, in ctx: CGContext) -> CGRect {
        if s.tool == .spray { return spray(s, index: i, in: ctx) }
        return draw(piece(s, index: i), stroke: s, seedIndex: i, isDot: i == 0, in: ctx)
    }

    /// Draws the tail from the last midpoint to the final sample. Call once when the stroke ends.
    @discardableResult
    static func renderEnd(_ s: Stroke, in ctx: CGContext) -> CGRect {
        if s.points.count == 1, let first = s.points.first, usesFlowDabs(s) {
            return topUpTap(s, at: first, in: ctx)
        }
        guard s.tool != .spray, let pc = endPiece(s) else { return .null }
        return draw(pc, stroke: s, seedIndex: s.points.count, isDot: false, in: ctx)
    }

    /// Replays a whole stroke at its opacity. (The piece-by-piece calls above draw at full strength;
    /// the canvas lays a live see-through stroke over the drawing itself.)
    static func render(_ s: Stroke, in ctx: CGContext, finished: Bool) {
        ctx.withOpacity(s.opacity, in: s.bounds, blend: s.blendMode) {
            for i in s.points.indices {
                renderSegment(s, index: i, in: ctx)
            }
            if finished {
                renderEnd(s, in: ctx)
            }
        }
    }

    private static func point(on pc: Piece, t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * pc.a.x + 2 * u * t * pc.c.x + t * t * pc.b.x,
                       y: u * u * pc.a.y + 2 * u * t * pc.c.y + t * t * pc.b.y)
    }

    /// Direction of travel along the curve at `t`, as a unit vector.
    private static func tangent(on pc: Piece, t: CGFloat) -> CGPoint {
        let dx = 2 * (1 - t) * (pc.c.x - pc.a.x) + 2 * t * (pc.b.x - pc.c.x)
        let dy = 2 * (1 - t) * (pc.c.y - pc.a.y) + 2 * t * (pc.b.y - pc.c.y)
        let l = hypot(dx, dy)
        return l > 0.0001 ? CGPoint(x: dx / l, y: dy / l) : CGPoint(x: 1, y: 0)
    }

    /// Paper texture, 0...1, fixed to the canvas so overlapping strokes skip the same hollows.
    /// Smooth value noise, so the hollows are blobs a few points across rather than single pixels.
    static func tooth(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        let cell: CGFloat = 2.5
        let fx = x / cell, fy = y / cell
        let ix = floor(fx), iy = floor(fy)
        func h(_ i: CGFloat, _ j: CGFloat) -> CGFloat {
            let a = UInt64(bitPattern: Int64(i)), b = UInt64(bitPattern: Int64(j))
            var r = SplitMix64(state: (a &* 0x9E37_79B9_7F4A_7C15) ^ (b &* 0xC2B2_AE3D_27D4_EB4F))
            return r.unit()
        }
        func smooth(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }
        let u = smooth(fx - ix), v = smooth(fy - iy)
        let top = h(ix, iy) + (h(ix + 1, iy) - h(ix, iy)) * u
        let bottom = h(ix, iy + 1) + (h(ix + 1, iy + 1) - h(ix, iy + 1)) * u
        return top + (bottom - top) * v
    }

    private static func fillDot(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    private static func draw(_ pc: Piece, stroke s: Stroke, seedIndex: Int, isDot: Bool, in ctx: CGContext) -> CGRect {
        let maxW = max(pc.wa, pc.wb)
        let minX = min(pc.a.x, pc.b.x, pc.c.x), maxX = max(pc.a.x, pc.b.x, pc.c.x)
        let minY = min(pc.a.y, pc.b.y, pc.c.y), maxY = max(pc.a.y, pc.b.y, pc.c.y)
        // Charcoal specks and pastel streaks reach out to about 0.75 of the width.
        let pad = maxW * 0.75 + 3
        let dirty = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -pad, dy: -pad)

        // Length of the control polygon: an upper bound on the curve length, good enough for step counts.
        let len = hypot(pc.c.x - pc.a.x, pc.c.y - pc.a.y) + hypot(pc.b.x - pc.c.x, pc.b.y - pc.c.y)

        ctx.saveGState()
        defer { ctx.restoreGState() }

        switch s.tool {
        case .pen where usesFlowDabs(s):
            drawFlowDabs(pc, stroke: s, isDot: isDot || len < 0.01, len: len, in: ctx)

        case .pen where s.penTip.nibAngle != nil:
            drawNib(pc, angle: s.penTip.nibAngle ?? 0, color: s.color, isDot: isDot || len < 0.01, len: len, in: ctx)

        case .highlighter:
            drawChisel(pc, stroke: s, isDot: isDot || len < 0.01, len: len, in: ctx)

        case .pencil where s.pencilKind != .graphite:
            drawMedium(pc, stroke: s, seedIndex: seedIndex, isDot: isDot, len: len, in: ctx)

        case .pen, .eraser:
            ctx.setBlendMode(s.tool == .eraser ? .clear : .normal)
            ctx.setStrokeColor(s.color)
            ctx.setFillColor(s.color)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            if isDot || len < 0.01 {
                let r = pc.wa / 2
                ctx.fillEllipse(in: CGRect(x: pc.a.x - r, y: pc.a.y - r, width: 2 * r, height: 2 * r))
            } else {
                // Short straight runs with round caps, width eased along the curve: a smooth taper.
                let steps = max(1, min(32, Int((len / 1.5).rounded(.up))))
                var prev = pc.a
                for k in 1...steps {
                    let t = CGFloat(k) / CGFloat(steps)
                    let q = point(on: pc, t: t)
                    ctx.setLineWidth(pc.wa + (pc.wb - pc.wa) * t)
                    ctx.move(to: prev)
                    ctx.addLine(to: q)
                    ctx.strokePath()
                    prev = q
                }
            }

        case .pencil:
            // Graphite: many faint, slightly jittered dabs plus a few specks of grain.
            ctx.setBlendMode(.normal)
            var rng = SplitMix64(state: s.seed &+ UInt64(seedIndex) &* 0x9E37_79B9_7F4A_7C15)
            let spacing = max(0.4, min(pc.wa, pc.wb) * 0.18)
            let count = isDot ? 1 : max(1, Int((len / spacing).rounded(.up)))
            for k in 0..<count {
                let t: CGFloat = isDot ? 0 : CGFloat(k + 1) / CGFloat(count)
                let q = point(on: pc, t: t)
                let w = pc.wa + (pc.wb - pc.wa) * t
                let pr = min(max(pc.pa + (pc.pb - pc.pa) * t, 0), 1)
                let r = w / 2
                let alpha = (0.04 + 0.16 * pr) * (0.6 + 0.4 * rng.unit()) * s.flow
                ctx.setFillColor(s.color.copy(alpha: alpha) ?? s.color)
                let jx = rng.signed() * r * 0.25
                let jy = rng.signed() * r * 0.25
                ctx.fillEllipse(in: CGRect(x: q.x + jx - r, y: q.y + jy - r, width: 2 * r, height: 2 * r))

                ctx.setFillColor(s.color.copy(alpha: min(1, alpha * 1.6)) ?? s.color)
                for _ in 0..<2 {
                    let ang = rng.unit() * 2 * CGFloat.pi
                    let d = rng.unit() * r * 1.05
                    let gr = max(0.3, r * 0.16)
                    let gx = q.x + cos(ang) * d
                    let gy = q.y + sin(ang) * d
                    ctx.fillEllipse(in: CGRect(x: gx - gr, y: gy - gr, width: 2 * gr, height: 2 * gr))
                }
            }

        default:
            break
        }
        return dirty
    }

    // MARK: Flow

    /// The pen paints in see-through dabs when its flow is below 1, so paint builds up where it goes
    /// back over itself. At full flow it keeps its solid, smooth drawing.
    private static func usesFlowDabs(_ s: Stroke) -> Bool { s.tool == .pen && s.flow < 1 }

    /// Dab thickness across the direction of travel: the round tip's diameter, or a nib's thickness.
    private static func dabThickness(_ s: Stroke, width w: CGFloat) -> CGFloat {
        s.penTip.nibAngle == nil ? w : max(1, w * 0.15)
    }

    /// Alpha for each dab, so that one pass with dabs `spacing` apart over a tip `thickness` across
    /// comes to `flow` in the middle: the dabs over a point compound to 1 - (1 - a)^(thickness / spacing).
    static func dabAlpha(flow: CGFloat, spacing: CGFloat, thickness: CGFloat) -> CGFloat {
        1 - pow(1 - min(max(flow, 0), 1), min(1, spacing / max(thickness, 0.0001)))
    }

    private static func stamp(_ s: Stroke, at q: CGPoint, width w: CGFloat, alpha: CGFloat, in ctx: CGContext) {
        ctx.setFillColor(s.color.copy(alpha: alpha) ?? s.color)
        guard let angle = s.penTip.nibAngle else {
            fillDot(ctx, q.x, q.y, w / 2)
            return
        }
        // A nib: a thin bar, `w` long, lying along the nib.
        let n = CGPoint(x: cos(angle), y: sin(angle)), perp = CGPoint(x: -n.y, y: n.x)
        let h = w / 2, t = dabThickness(s, width: w) / 2
        ctx.move(to: CGPoint(x: q.x - n.x * h - perp.x * t, y: q.y - n.y * h - perp.y * t))
        ctx.addLine(to: CGPoint(x: q.x + n.x * h - perp.x * t, y: q.y + n.y * h - perp.y * t))
        ctx.addLine(to: CGPoint(x: q.x + n.x * h + perp.x * t, y: q.y + n.y * h + perp.y * t))
        ctx.addLine(to: CGPoint(x: q.x - n.x * h + perp.x * t, y: q.y - n.y * h + perp.y * t))
        ctx.closePath()
        ctx.fillPath()
    }

    /// Evenly spaced see-through dabs along the piece.
    private static func drawFlowDabs(_ pc: Piece, stroke s: Stroke, isDot: Bool, len: CGFloat, in ctx: CGContext) {
        ctx.setBlendMode(.normal)
        let thick = dabThickness(s, width: min(pc.wa, pc.wb))
        let target = max(0.5, thick * 0.1)
        if isDot {
            // The first dab of a stroke: as faint as one along the line, so the start doesn't blot.
            // A tap that never moves is topped up to the full flow when it ends (see `topUpTap`).
            stamp(s, at: pc.a, width: pc.wa, alpha: dabAlpha(flow: s.flow, spacing: target, thickness: thick), in: ctx)
            return
        }
        let count = max(1, Int((len / target).rounded(.up)))
        let a = dabAlpha(flow: s.flow, spacing: len / CGFloat(count), thickness: thick)
        for k in 1...count {
            let t = CGFloat(k) / CGFloat(count)
            stamp(s, at: point(on: pc, t: t), width: pc.wa + (pc.wb - pc.wa) * t, alpha: a, in: ctx)
        }
    }

    /// A tap with a flow pen: brings the single faint first dab up to the full flow.
    private static func topUpTap(_ s: Stroke, at p: StrokePoint, in ctx: CGContext) -> CGRect {
        let w = width(for: s, pressure: p.pressure)
        let thick = dabThickness(s, width: w)
        let first = dabAlpha(flow: s.flow, spacing: max(0.5, thick * 0.1), thickness: thick)
        let extra = 1 - (1 - s.flow) / (1 - first)
        guard extra > 0 else { return .null }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setBlendMode(.normal)
        stamp(s, at: p.location, width: w, alpha: extra, in: ctx)
        let r = w / 2 + 2
        return CGRect(x: p.location.x - r, y: p.location.y - r, width: 2 * r, height: 2 * r)
    }

    /// A flat calligraphy nib held at a fixed angle: each step fills the shape the nib sweeps
    /// between two points, and outlines it with a hairline so moves along the nib still show
    /// and neighbouring steps join without seams.
    private static func drawNib(_ pc: Piece, angle: CGFloat, color: CGColor, isDot: Bool, len: CGFloat,
                                in ctx: CGContext) {
        let n = CGPoint(x: cos(angle), y: sin(angle))
        let hair = max(0.7, min(pc.wa, pc.wb) * 0.1)
        ctx.setBlendMode(.normal)
        ctx.setFillColor(color)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(hair)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)

        func ends(_ q: CGPoint, _ w: CGFloat) -> (CGPoint, CGPoint) {
            let h = max(0, w / 2 - hair / 2)
            return (CGPoint(x: q.x - n.x * h, y: q.y - n.y * h), CGPoint(x: q.x + n.x * h, y: q.y + n.y * h))
        }

        if isDot {
            let (l, r) = ends(pc.a, pc.wa)
            ctx.move(to: l)
            ctx.addLine(to: r)
            ctx.strokePath()
            return
        }
        let steps = max(1, min(32, Int((len / 1.5).rounded(.up))))
        var prev = pc.a
        var prevW = pc.wa
        for k in 1...steps {
            let t = CGFloat(k) / CGFloat(steps)
            let q = point(on: pc, t: t)
            let w = pc.wa + (pc.wb - pc.wa) * t
            let (l0, r0) = ends(prev, prevW)
            let (l1, r1) = ends(q, w)
            ctx.move(to: l0)
            ctx.addLine(to: r0)
            ctx.addLine(to: r1)
            ctx.addLine(to: l1)
            ctx.closePath()
            ctx.drawPath(using: .fillStroke)
            prev = q
            prevW = w
        }
    }

    /// Size of the highlighter's flat tip: upright, so strokes across a line of text are the full
    /// thickness and strokes down the page are narrow.
    static func chiselSize(_ s: Stroke) -> CGSize {
        CGSize(width: max(1.5, s.size * 0.3), height: s.size)
    }

    /// The highlighter: each step fills everything the flat tip sweeps over between two points, in
    /// solid colour. The stroke is laid down see-through as a whole, so overlaps don't darken.
    private static func drawChisel(_ pc: Piece, stroke s: Stroke, isDot: Bool, len: CGFloat, in ctx: CGContext) {
        let tip = chiselSize(s)
        let hw = tip.width / 2, hh = tip.height / 2
        func corners(_ q: CGPoint) -> [CGPoint] {
            [CGPoint(x: q.x - hw, y: q.y - hh), CGPoint(x: q.x + hw, y: q.y - hh),
             CGPoint(x: q.x + hw, y: q.y + hh), CGPoint(x: q.x - hw, y: q.y + hh)]
        }
        ctx.setBlendMode(.normal)
        ctx.setFillColor(s.color)
        if isDot {
            ctx.fill(CGRect(x: pc.a.x - hw, y: pc.a.y - hh, width: tip.width, height: tip.height))
            return
        }
        let steps = max(1, min(32, Int((len / 1.5).rounded(.up))))
        var prev = pc.a
        for k in 1...steps {
            let q = point(on: pc, t: CGFloat(k) / CGFloat(steps))
            let hull = convexHull(corners(prev) + corners(q))
            if let first = hull.first {
                ctx.move(to: first)
                for p in hull.dropFirst() { ctx.addLine(to: p) }
                ctx.closePath()
                ctx.fillPath()
            }
            prev = q
        }
    }

    /// Convex hull of a few points, in order around the edge (Andrew's monotone chain).
    static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        let pts = points.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        guard pts.count > 2 else { return pts }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [CGPoint] = [], upper: [CGPoint] = []
        for p in pts {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        for p in pts.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    /// Charcoal, chalk and pastel: seeded dabs and specks along the curve, like graphite but
    /// each with its own weight and texture.
    private static func drawMedium(_ pc: Piece, stroke s: Stroke, seedIndex: Int, isDot: Bool, len: CGFloat,
                                   in ctx: CGContext) {
        ctx.setBlendMode(.normal)
        var rng = SplitMix64(state: s.seed &+ UInt64(seedIndex) &* 0x9E37_79B9_7F4A_7C15)
        let kind = s.pencilKind
        let spacingFactor: CGFloat = kind == .chalk ? 0.25 : (kind == .pastel ? 0.15 : 0.2)
        let spacing = max(0.5, min(pc.wa, pc.wb) * spacingFactor)
        let count = isDot ? 1 : max(1, Int((len / spacing).rounded(.up)))
        func paint(_ alpha: CGFloat) { ctx.setFillColor(s.color.copy(alpha: min(1, alpha) * s.flow) ?? s.color) }

        for k in 0..<count {
            let t: CGFloat = isDot ? 0 : CGFloat(k + 1) / CGFloat(count)
            let q = point(on: pc, t: t)
            let w = pc.wa + (pc.wb - pc.wa) * t
            let pr = min(max(pc.pa + (pc.pb - pc.pa) * t, 0), 1)
            let r = w / 2

            switch kind {
            case .charcoal:
                // Dark, rough-edged smudge with heavy grains thrown out past the edge.
                let alpha = (0.15 + 0.35 * pr) * (0.5 + 0.5 * rng.unit())
                paint(alpha)
                let rx = r * (0.75 + 0.3 * rng.unit()), ry = r * (0.75 + 0.3 * rng.unit())
                let jx = rng.signed() * r * 0.2, jy = rng.signed() * r * 0.2
                ctx.fillEllipse(in: CGRect(x: q.x + jx - rx, y: q.y + jy - ry, width: 2 * rx, height: 2 * ry))
                paint(alpha * 2.5)
                for _ in 0..<4 {
                    let ang = rng.unit() * 2 * CGFloat.pi
                    let d = rng.unit() * r * 1.3
                    let gr = max(0.4, r * 0.12 * (0.5 + rng.unit()))
                    let gx = q.x + cos(ang) * d, gy = q.y + sin(ang) * d
                    if tooth(gx, gy) > 0.3 { fillDot(ctx, gx, gy, gr) }
                }

            case .chalk:
                // Dry specks that only catch the raised paper: hollows stay empty.
                let threshold = 0.65 - 0.35 * pr
                let specks = min(400, max(4, Int((r * r * 0.8).rounded())))
                let gr = min(max(0.35, r * 0.1), 0.6)
                for _ in 0..<specks {
                    let ang = rng.unit() * 2 * CGFloat.pi
                    let d = r * 1.05 * rng.unit().squareRoot()
                    let a = (0.5 + 0.4 * rng.unit()) * (0.5 + 0.5 * pr)
                    let gx = q.x + cos(ang) * d, gy = q.y + sin(ang) * d
                    if tooth(gx, gy) > threshold {
                        paint(a)
                        fillDot(ctx, gx, gy, gr)
                    }
                }

            case .pastel:
                // Soft, wide, creamy dabs with fine streaks along the direction of travel.
                let alpha = (0.10 + 0.22 * pr) * (0.7 + 0.3 * rng.unit())
                paint(alpha)
                let rr = r * (0.9 + 0.1 * rng.unit())
                fillDot(ctx, q.x + rng.signed() * r * 0.1, q.y + rng.signed() * r * 0.1, rr)
                let dir = tangent(on: pc, t: t)
                let perp = CGPoint(x: -dir.y, y: dir.x)
                ctx.setLineWidth(max(0.4, r * 0.08))
                ctx.setLineCap(.round)
                ctx.setStrokeColor(s.color.copy(alpha: min(1, alpha * 1.5) * s.flow) ?? s.color)
                for _ in 0..<2 {
                    let off = rng.signed() * r * 0.9
                    let cx = q.x + perp.x * off, cy = q.y + perp.y * off
                    guard tooth(cx, cy) > 0.2 else { continue }
                    let h = r * 0.3
                    ctx.move(to: CGPoint(x: cx - dir.x * h, y: cy - dir.y * h))
                    ctx.addLine(to: CGPoint(x: cx + dir.x * h, y: cy + dir.y * h))
                    ctx.strokePath()
                }

            case .graphite:
                break
            }
        }
    }

    /// Spray can: each sample scatters seeded dots over a disc, more of them with more pressure.
    /// The canvas adds samples on a timer while the pen is held, so paint builds up in one place.
    private static func spray(_ s: Stroke, index i: Int, in ctx: CGContext) -> CGRect {
        let pt = s.points[i]
        let radius = max(2, s.size / 2)
        let p = min(max(pt.pressure, 0.05), 1)
        // Mix the index in, so each sample's stream isn't the last one's shifted by a step.
        var mixer = SplitMix64(state: s.seed ^ (UInt64(i) &* 0xD1B5_4A32_D192_ED03))
        var rng = SplitMix64(state: mixer.next())
        let count = max(2, Int(((4 + s.size * 0.5) * (0.25 + 0.75 * p)).rounded()))
        let dot = max(0.5, s.size * 0.025)

        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setBlendMode(.normal)
        ctx.setFillColor(s.flow < 1 ? (s.color.copy(alpha: s.flow) ?? s.color) : s.color)
        for _ in 0..<count {
            let ang = rng.unit() * 2 * CGFloat.pi
            let d = radius * rng.unit().squareRoot()
            let x = pt.location.x + cos(ang) * d
            let y = pt.location.y + sin(ang) * d
            ctx.fillEllipse(in: CGRect(x: x - dot, y: y - dot, width: 2 * dot, height: 2 * dot))
        }
        let r = radius + dot + 1
        return CGRect(x: pt.location.x - r, y: pt.location.y - r, width: 2 * r, height: 2 * r)
    }
}
