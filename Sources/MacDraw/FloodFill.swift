import CoreGraphics

enum FillTolerance: Int, CaseIterable {
    case low = 0, medium, high

    /// Largest difference per colour channel (0–255) still counted as the same colour.
    var value: Int {
        switch self {
        case .low: return 8
        case .medium: return 40
        case .high: return 96
        }
    }

    var name: String {
        switch self {
        case .low: return "Low tolerance"
        case .medium: return "Medium tolerance"
        case .high: return "High tolerance"
        }
    }
}

/// Flood fill and colour picking on the canvas bitmap (8-bit premultiplied RGBA, first row at
/// the top, as CanvasView makes it). Colours are compared as if composited on white, so empty
/// (transparent) pixels count as white, which is how they look on screen.
enum FloodFill {
    static func pixel(in ctx: CGContext, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8)? {
        guard let data = ctx.data, x >= 0, y >= 0, x < ctx.width, y < ctx.height else { return nil }
        let p = data.assumingMemoryBound(to: UInt8.self) + y * ctx.bytesPerRow + x * 4
        let a = 255 - Int(p[3])
        return (UInt8(min(255, Int(p[0]) + a)), UInt8(min(255, Int(p[1]) + a)), UInt8(min(255, Int(p[2]) + a)))
    }

    /// A grayscale mask of the area joined to the seed pixel that matches its colour, grown by one
    /// pixel to cover anti-aliased edges. Limited to `limit`, in pixels. The rect is in pixels too.
    static func mask(in ctx: CGContext, seedX sx: Int, seedY sy: Int, limit: CGRect,
                     tolerance: Int) -> (image: CGImage, pixelRect: CGRect)? {
        guard let data = ctx.data else { return nil }
        let buf = data.assumingMemoryBound(to: UInt8.self)
        let bpr = ctx.bytesPerRow
        let lx0 = max(0, Int(limit.minX.rounded(.down))), ly0 = max(0, Int(limit.minY.rounded(.down)))
        let lx1 = min(ctx.width, Int(limit.maxX.rounded(.up))), ly1 = min(ctx.height, Int(limit.maxY.rounded(.up)))
        guard sx >= lx0, sx < lx1, sy >= ly0, sy < ly1 else { return nil }
        let lw = lx1 - lx0, lh = ly1 - ly0

        func composite(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let p = buf + y * bpr + x * 4
            let a = 255 - Int(p[3])
            return (Int(p[0]) + a, Int(p[1]) + a, Int(p[2]) + a)
        }
        let seed = composite(sx, sy)
        func matches(_ x: Int, _ y: Int) -> Bool {
            let c = composite(x, y)
            return abs(c.0 - seed.0) <= tolerance && abs(c.1 - seed.1) <= tolerance && abs(c.2 - seed.2) <= tolerance
        }

        // Scanline fill. `filled` covers the limit rect; index = (y - ly0) * lw + (x - lx0).
        var filled = [UInt8](repeating: 0, count: lw * lh)
        var minX = sx, maxX = sx, minY = sy, maxY = sy
        var stack: [(Int, Int)] = [(sx, sy)]
        while let next = stack.popLast() {
            let (x, y) = next
            let row = (y - ly0) * lw - lx0
            if filled[row + x] != 0 || !matches(x, y) { continue }
            var l = x, r = x
            while l > lx0 && filled[row + l - 1] == 0 && matches(l - 1, y) { l -= 1 }
            while r < lx1 - 1 && filled[row + r + 1] == 0 && matches(r + 1, y) { r += 1 }
            for i in l...r { filled[row + i] = 1 }
            minX = min(minX, l); maxX = max(maxX, r)
            minY = min(minY, y); maxY = max(maxY, y)
            for ny in [y - 1, y + 1] where ny >= ly0 && ny < ly1 {
                let nrow = (ny - ly0) * lw - lx0
                var inRun = false
                for i in l...r {
                    if filled[nrow + i] == 0 && matches(i, ny) {
                        if !inRun { stack.append((i, ny)) }
                        inRun = true
                    } else {
                        inRun = false
                    }
                }
            }
        }

        // Grow by one pixel (horizontally, then vertically) into the mask.
        let bx0 = max(lx0, minX - 1), by0 = max(ly0, minY - 1)
        let bx1 = min(lx1 - 1, maxX + 1), by1 = min(ly1 - 1, maxY + 1)
        let bw = bx1 - bx0 + 1, bh = by1 - by0 + 1

        var wide = [UInt8](repeating: 0, count: bw * bh)
        for y in by0...by1 {
            let src = (y - ly0) * lw - lx0
            let dst = (y - by0) * bw - bx0
            for x in bx0...bx1 {
                if filled[src + x] != 0
                    || (x > lx0 && filled[src + x - 1] != 0)
                    || (x < lx1 - 1 && filled[src + x + 1] != 0) {
                    wide[dst + x] = 1
                }
            }
        }

        guard let maskCtx = CGContext(data: nil, width: bw, height: bh, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let mdata = maskCtx.data else { return nil }
        let mbuf = mdata.assumingMemoryBound(to: UInt8.self)
        let mbpr = maskCtx.bytesPerRow
        for j in 0..<bh {
            for i in 0..<bw {
                let on = wide[j * bw + i] != 0
                    || (j > 0 && wide[(j - 1) * bw + i] != 0)
                    || (j < bh - 1 && wide[(j + 1) * bw + i] != 0)
                mbuf[j * mbpr + i] = on ? 255 : 0
            }
        }
        guard let image = maskCtx.makeImage() else { return nil }
        return (image, CGRect(x: bx0, y: by0, width: bw, height: bh))
    }

    /// Replays a fill into a y-down context.
    @discardableResult
    static func render(_ f: FillItem, in ctx: CGContext) -> CGRect {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // The context is y-down, so flip about the rect's middle to keep the mask upright.
        ctx.translateBy(x: 0, y: f.rect.minY + f.rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.clip(to: f.rect, mask: f.mask)
        ctx.setBlendMode(.normal)
        ctx.setFillColor(f.color)
        ctx.fill(f.rect)
        return f.rect
    }
}
