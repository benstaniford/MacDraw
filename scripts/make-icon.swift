// Draws the app icon at every size an .iconset needs.
// Usage: swift scripts/make-icon.swift <output.iconset>
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write("usage: make-icon.swift <output.iconset>\n".data(using: .utf8)!)
    exit(1)
}
let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func render(_ px: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)

    // Rounded-square tile with a blue → purple gradient.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                      cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space,
                              colors: [CGColor(srgbRed: 0.20, green: 0.45, blue: 0.95, alpha: 1),
                                       CGColor(srgbRed: 0.55, green: 0.25, blue: 0.85, alpha: 1)] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [])
    ctx.restoreGState()

    // Sheet of paper.
    let paper = CGPath(roundedRect: CGRect(x: 230, y: 230, width: 564, height: 564),
                       cornerWidth: 40, cornerHeight: 40, transform: nil)
    ctx.addPath(paper)
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    ctx.fillPath()

    // A pressure-tapered squiggle.
    ctx.setStrokeColor(CGColor(srgbRed: 0.12, green: 0.14, blue: 0.22, alpha: 1))
    ctx.setLineCap(.round)
    var prev = CGPoint(x: 310, y: 400)
    let steps = 80
    for i in 1...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let p = CGPoint(x: 310 + 404 * t, y: 400 + 110 * sin(t * CGFloat.pi * 2.2) + 150 * t)
        ctx.setLineWidth(6 + 34 * sin(t * CGFloat.pi))
        ctx.move(to: prev)
        ctx.addLine(to: p)
        ctx.strokePath()
        prev = p
    }
    return ctx.makeImage()!
}

let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in sizes {
    let url = outDir.appendingPathComponent(name + ".png")
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        exit(1)
    }
    CGImageDestinationAddImage(dest, render(px), nil)
    guard CGImageDestinationFinalize(dest) else { exit(1) }
}
