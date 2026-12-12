import AppKit

/// Toolbar icons and tool cursors. SF Symbols where there is a good one, drawn by hand otherwise.
enum Icons {
    static func image(for tool: Tool) -> NSImage {
        if let name = tool.symbol,
           let img = NSImage(systemSymbolName: name, accessibilityDescription: tool.name) {
            return img.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)) ?? img
        }
        return tool == .spray ? sprayCan() : bucket()
    }

    private static func template(_ size: CGFloat, _ draw: @escaping () -> Void) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            NSColor.black.set()
            draw()
            return true
        }
        img.isTemplate = true
        return img
    }

    static func sprayCan() -> NSImage {
        template(20) {
            let body = NSBezierPath(roundedRect: NSRect(x: 3, y: 8.5, width: 8, height: 10), xRadius: 2, yRadius: 2)
            body.lineWidth = 1.4
            body.stroke()
            NSBezierPath(rect: NSRect(x: 5, y: 5, width: 4, height: 3.5)).fill()
            NSBezierPath(rect: NSRect(x: 9, y: 5.5, width: 2.5, height: 1.6)).fill()
            let mist: [(CGFloat, CGFloat)] = [(14, 3), (16.5, 5.5), (14, 6.8), (18, 3), (16, 9), (18.5, 8), (16.5, 1.3), (13.5, 10)]
            for (x, y) in mist {
                NSBezierPath(ovalIn: NSRect(x: x - 0.85, y: y - 0.85, width: 1.7, height: 1.7)).fill()
            }
        }
    }

    static func bucket() -> NSImage {
        template(20) {
            let body = NSBezierPath()
            body.move(to: NSPoint(x: 3, y: 8))
            body.line(to: NSPoint(x: 13, y: 8))
            body.line(to: NSPoint(x: 11.5, y: 18))
            body.line(to: NSPoint(x: 4.5, y: 18))
            body.close()
            body.lineWidth = 1.5
            body.lineJoinStyle = .round
            body.stroke()

            let handle = NSBezierPath()
            handle.move(to: NSPoint(x: 4.5, y: 8))
            handle.curve(to: NSPoint(x: 11.5, y: 8), controlPoint1: NSPoint(x: 4.5, y: 2), controlPoint2: NSPoint(x: 11.5, y: 2))
            handle.lineWidth = 1.2
            handle.stroke()

            let pour = NSBezierPath()
            pour.move(to: NSPoint(x: 13, y: 8.5))
            pour.curve(to: NSPoint(x: 16.5, y: 12.5), controlPoint1: NSPoint(x: 15.5, y: 8.5), controlPoint2: NSPoint(x: 16.5, y: 10))
            pour.lineWidth = 1.5
            pour.stroke()
            NSBezierPath(ovalIn: NSRect(x: 15, y: 12.5, width: 3, height: 4.5)).fill()
        }
    }

    static func shape(_ kind: ShapeKind) -> NSImage {
        let img = NSImage(size: NSSize(width: 22, height: 16), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let item = ShapeItem(kind: kind, start: CGPoint(x: 2.5, y: 2.5), end: CGPoint(x: 19.5, y: 13.5),
                                 color: CGColor(gray: 0, alpha: 1), width: 1.3, fillStyle: .outline, arrowHeads: .end)
            ShapeRenderer.render(item, in: ctx)
            return true
        }
        img.isTemplate = true
        return img
    }

    /// A short wavy stroke drawn with the real renderer, for menus of pen tips and pencil media.
    static func brushSample(tip: PenTip) -> NSImage {
        strokeSample(Stroke(tool: .pen, color: CGColor(gray: 0, alpha: 1), size: 4, seed: 1, penTip: tip))
    }

    static func pencilSample(kind: PencilKind) -> NSImage {
        strokeSample(Stroke(tool: .pencil, color: CGColor(gray: 0, alpha: 1), size: 4, seed: 1, pencilKind: kind))
    }

    private static func strokeSample(_ s: Stroke) -> NSImage {
        var pts: [StrokePoint] = []
        for k in 0...20 {
            let t = CGFloat(k) / 20
            let x: CGFloat = 6 + 36 * t
            let y: CGFloat = 9 - 4 * sin(t * 2 * CGFloat.pi)
            let p: CGFloat = 0.45 + 0.55 * sin(t * CGFloat.pi)
            pts.append(StrokePoint(location: CGPoint(x: x, y: y), pressure: p))
        }
        s.points = pts
        let img = NSImage(size: NSSize(width: 48, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            BrushRenderer.render(s, in: ctx, finished: true)
            return true
        }
        img.isTemplate = true
        return img
    }

    static func lineSample(width: CGFloat) -> NSImage {
        let img = NSImage(size: NSSize(width: 56, height: 16), flipped: true) { _ in
            NSColor.black.setFill()
            let h = min(width, 14)
            NSBezierPath(rect: NSRect(x: 4, y: 8 - h / 2, width: 48, height: h)).fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    /// The current colour, with a little arrow saying it opens something.
    static func colorChip(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 38, height: 24), flipped: false) { _ in
            let chip = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 26, height: 21), xRadius: 4, yRadius: 4)
            NSColor.white.setFill() // behind a translucent colour
            chip.fill()
            color.setFill()
            chip.fill()
            NSColor.tertiaryLabelColor.setStroke()
            chip.lineWidth = 1
            chip.stroke()
            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: 31, y: 14))
            arrow.line(to: NSPoint(x: 37, y: 14))
            arrow.line(to: NSPoint(x: 34, y: 10))
            arrow.close()
            NSColor.secondaryLabelColor.setFill()
            arrow.fill()
            return true
        }
    }

    // MARK: - Cursors

    static let eyedropperCursor: NSCursor = {
        guard let symbol = NSImage(systemSymbolName: "eyedropper", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 15, weight: .medium))
        else { return .crosshair }
        // The tip is at the bottom left.
        return outlinedCursor(symbol, hotSpot: NSPoint(x: 1, y: symbol.size.height - 1))
    }()

    static let fillCursor: NSCursor = {
        outlinedCursor(bucket(), hotSpot: NSPoint(x: 16.5, y: 17))
    }()

    private static func tinted(_ img: NSImage, _ color: NSColor) -> NSImage {
        NSImage(size: img.size, flipped: false) { r in
            img.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
    }

    /// Black with a white outline, so it shows on any colour. `hotSpot` is from the top left.
    private static func outlinedCursor(_ img: NSImage, hotSpot: NSPoint) -> NSCursor {
        let pad: CGFloat = 2
        let w = img.size.width, h = img.size.height
        let white = tinted(img, .white), black = tinted(img, .black)
        let offsets: [CGFloat] = [-1, 0, 1]
        let out = NSImage(size: NSSize(width: w + 2 * pad, height: h + 2 * pad), flipped: false) { _ in
            for dx in offsets {
                for dy in offsets where dx != 0 || dy != 0 {
                    white.draw(in: NSRect(x: pad + dx, y: pad + dy, width: w, height: h))
                }
            }
            black.draw(in: NSRect(x: pad, y: pad, width: w, height: h))
            return true
        }
        return NSCursor(image: out, hotSpot: NSPoint(x: hotSpot.x + pad, y: hotSpot.y + pad))
    }
}
