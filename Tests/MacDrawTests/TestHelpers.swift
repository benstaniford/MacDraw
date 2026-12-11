import CoreGraphics
@testable import MacDraw

/// A small RGBA bitmap with the same y-down point coordinates the canvas uses.
func makeBitmap(width: Int = 100, height: Int = 100) -> CGContext {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    return ctx
}

/// Raw RGBA bytes of the bitmap.
func pixels(_ ctx: CGContext) -> [UInt8] {
    let count = ctx.bytesPerRow * ctx.height
    let ptr = ctx.data!.bindMemory(to: UInt8.self, capacity: count)
    return Array(UnsafeBufferPointer(start: ptr, count: count))
}

/// Number of pixels with any alpha.
func paintedPixelCount(_ ctx: CGContext) -> Int {
    let px = pixels(ctx)
    return stride(from: 3, to: px.count, by: 4).filter { px[$0] > 0 }.count
}

/// Alpha at a point given in top-left, y-down coordinates.
func alpha(_ ctx: CGContext, x: Int, y: Int) -> UInt8 {
    pixels(ctx)[y * ctx.bytesPerRow + x * 4 + 3]
}

func makeStroke(_ tool: Tool, size: CGFloat = 6, seed: UInt64 = 42,
                points: [(CGFloat, CGFloat, CGFloat)]) -> Stroke {
    let s = Stroke(tool: tool, color: CGColor(red: 0, green: 0, blue: 0, alpha: 1), size: size, seed: seed)
    s.points = points.map { StrokePoint(location: CGPoint(x: $0.0, y: $0.1), pressure: $0.2) }
    return s
}

/// A horizontal line across the middle of a 100x100 bitmap.
func horizontalLine(pressure: CGFloat = 1) -> [(CGFloat, CGFloat, CGFloat)] {
    stride(from: CGFloat(10), through: 90, by: 5).map { ($0, 50, pressure) }
}
