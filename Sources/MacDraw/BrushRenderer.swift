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
        func w(_ k: Int) -> CGFloat { width(tool: s.tool, size: s.size, pressure: pts[k].pressure) }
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
        func w(_ k: Int) -> CGFloat { width(tool: s.tool, size: s.size, pressure: pts[k].pressure) }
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
        guard s.tool != .spray, let pc = endPiece(s) else { return .null }
        return draw(pc, stroke: s, seedIndex: s.points.count, isDot: false, in: ctx)
    }

    /// Replays a whole stroke at its opacity. (The piece-by-piece calls above draw at full strength;
    /// the canvas lays a live see-through stroke over the drawing itself.)
    static func render(_ s: Stroke, in ctx: CGContext, finished: Bool) {
        ctx.withOpacity(s.opacity, in: s.bounds) {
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

    private static func draw(_ pc: Piece, stroke s: Stroke, seedIndex: Int, isDot: Bool, in ctx: CGContext) -> CGRect {
        let maxW = max(pc.wa, pc.wb)
        let minX = min(pc.a.x, pc.b.x, pc.c.x), maxX = max(pc.a.x, pc.b.x, pc.c.x)
        let minY = min(pc.a.y, pc.b.y, pc.c.y), maxY = max(pc.a.y, pc.b.y, pc.c.y)
        let pad = maxW / 2 + 3
        let dirty = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -pad, dy: -pad)

        // Length of the control polygon: an upper bound on the curve length, good enough for step counts.
        let len = hypot(pc.c.x - pc.a.x, pc.c.y - pc.a.y) + hypot(pc.b.x - pc.c.x, pc.b.y - pc.c.y)

        ctx.saveGState()
        defer { ctx.restoreGState() }

        switch s.tool {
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
                let alpha = (0.04 + 0.16 * pr) * (0.6 + 0.4 * rng.unit())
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
        ctx.setFillColor(s.color)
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
