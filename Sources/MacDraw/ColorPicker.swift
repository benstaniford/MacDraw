import AppKit

enum ColorMath {
    /// h, s, v in 0...1 → sRGB components in 0...1.
    static func hsbToRGB(_ h: CGFloat, _ s: CGFloat, _ v: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        let hh = (h - h.rounded(.down)) * 6
        let f = hh - hh.rounded(.down)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        switch Int(hh) % 6 {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }

    static func color(h: CGFloat, s: CGFloat, b: CGFloat) -> NSColor {
        let c = hsbToRGB(h, s, b)
        return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
    }

    static func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? .black
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    static func color(hex: String) -> NSColor? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

/// A round swatch-style button filled with one colour.
func makeSwatchButton(_ color: NSColor, name: String?, side: CGFloat, radius: CGFloat,
                      tag: Int, target: AnyObject, action: Selector) -> NSButton {
    let b = NSButton(title: "", target: target, action: action)
    b.tag = tag
    b.isBordered = false
    b.wantsLayer = true
    b.layer?.backgroundColor = color.cgColor
    b.layer?.cornerRadius = radius
    b.layer?.borderWidth = 1
    b.layer?.borderColor = NSColor(white: 0.5, alpha: 0.5).cgColor
    b.refusesFirstResponder = true
    b.toolTip = name ?? ColorMath.hex(color)
    b.translatesAutoresizingMaskIntoConstraints = false
    b.widthAnchor.constraint(equalToConstant: side).isActive = true
    b.heightAnchor.constraint(equalToConstant: side).isActive = true
    return b
}

/// A hue (around) and saturation (out from the middle) disc at a fixed brightness.
final class ColorWheelView: NSView {
    var hue: CGFloat = 0 { didSet { needsDisplay = true } }
    var saturation: CGFloat = 0 { didSet { needsDisplay = true } }
    var brightness: CGFloat = 1 {
        didSet {
            if brightness != oldValue {
                wheel = nil
                needsDisplay = true
            }
        }
    }
    var onChange: (() -> Void)?

    private var wheel: CGImage?
    private var wheelScale: CGFloat = 0

    private var radius: CGFloat { max(1, min(bounds.width, bounds.height) / 2 - 6) }
    private var center: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = window?.backingScaleFactor ?? 2
        if wheel == nil || wheelScale != scale {
            wheel = makeWheel(scale: scale)
            wheelScale = scale
        }
        let r = radius
        let rect = CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
        if let img = wheel { ctx.draw(img, in: rect) }

        // Marker at the current colour.
        let angle = hue * 2 * .pi
        let m = CGPoint(x: center.x + cos(angle) * saturation * r, y: center.y + sin(angle) * saturation * r)
        let ring = CGRect(x: m.x - 6, y: m.y - 6, width: 12, height: 12)
        ctx.setLineWidth(3)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.strokeEllipse(in: ring)
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.strokeEllipse(in: ring)
    }

    /// Row 0 of the image is the top, which is where a non-flipped view draws it.
    private func makeWheel(scale: CGFloat) -> CGImage? {
        let n = max(1, Int((2 * radius * scale).rounded(.up)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        let buf = data.assumingMemoryBound(to: UInt8.self)
        let bpr = ctx.bytesPerRow
        let rp = CGFloat(n) / 2
        for j in 0..<n {
            for i in 0..<n {
                let dx = CGFloat(i) + 0.5 - rp
                let dy = rp - (CGFloat(j) + 0.5)
                let d = hypot(dx, dy)
                let alpha = min(1, max(0, rp - d + 0.5))
                let o = j * bpr + i * 4
                if alpha <= 0 {
                    buf[o] = 0; buf[o + 1] = 0; buf[o + 2] = 0; buf[o + 3] = 0
                    continue
                }
                var h = atan2(dy, dx) / (2 * .pi)
                if h < 0 { h += 1 }
                let c = ColorMath.hsbToRGB(h, min(1, d / rp), brightness)
                buf[o] = UInt8((c.0 * alpha * 255).rounded())
                buf[o + 1] = UInt8((c.1 * alpha * 255).rounded())
                buf[o + 2] = UInt8((c.2 * alpha * 255).rounded())
                buf[o + 3] = UInt8((alpha * 255).rounded())
            }
        }
        return ctx.makeImage()
    }

    override func mouseDown(with e: NSEvent) { pick(e) }
    override func mouseDragged(with e: NSEvent) { pick(e) }

    private func pick(_ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let dx = p.x - center.x, dy = p.y - center.y
        var h = atan2(dy, dx) / (2 * .pi)
        if h < 0 { h += 1 }
        hue = h
        saturation = min(1, hypot(dx, dy) / radius)
        onChange?()
    }
}

/// The popover behind the colour button: a colour wheel, brightness, hex, preset swatches, and
/// a way into the full macOS colour panel.
final class ColorPickerController: NSViewController, NSTextFieldDelegate {
    var onPick: ((NSColor) -> Void)?

    var color: NSColor = .black {
        didSet {
            if !emitting && !color.isEqual(oldValue) { load() }
        }
    }

    static let presets: [NSColor] = {
        var list: [NSColor] = (0..<8).map { i in
            let v = CGFloat(i) / 7
            return NSColor(srgbRed: v, green: v, blue: v, alpha: 1)
        }
        let hues: [CGFloat] = [0, 0.07, 0.14, 0.3, 0.47, 0.58, 0.72, 0.85]
        let tones: [(CGFloat, CGFloat)] = [(0.95, 0.95), (0.9, 0.55), (0.35, 1)]
        for (s, b) in tones {
            for h in hues { list.append(ColorMath.color(h: h, s: s, b: b)) }
        }
        return list
    }()

    private let wheel = ColorWheelView()
    private var brightnessSlider: NSSlider!
    private let preview = NSView()
    private var hexField: NSTextField!
    private var emitting = false

    override func loadView() {
        wheel.translatesAutoresizingMaskIntoConstraints = false
        wheel.widthAnchor.constraint(equalToConstant: 200).isActive = true
        wheel.heightAnchor.constraint(equalToConstant: 200).isActive = true
        wheel.onChange = { [weak self] in self?.wheelChanged() }

        brightnessSlider = NSSlider(value: 1, minValue: 0, maxValue: 1, target: self, action: #selector(brightnessChanged(_:)))
        brightnessSlider.isContinuous = true
        brightnessSlider.toolTip = "Brightness"
        let dark = NSImageView(image: NSImage(systemSymbolName: "moon.fill", accessibilityDescription: "Darker") ?? NSImage())
        let light = NSImageView(image: NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: "Lighter") ?? NSImage())
        for v in [dark, light] { v.contentTintColor = .secondaryLabelColor }
        let brightnessRow = NSStackView(views: [dark, brightnessSlider, light])
        brightnessRow.spacing = 6

        preview.wantsLayer = true
        preview.layer?.cornerRadius = 5
        preview.layer?.borderWidth = 1
        preview.layer?.borderColor = NSColor(white: 0.5, alpha: 0.5).cgColor
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.widthAnchor.constraint(equalToConstant: 36).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 24).isActive = true

        hexField = NSTextField(string: "#000000")
        hexField.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        hexField.target = self
        hexField.action = #selector(hexEntered(_:))
        hexField.delegate = self
        hexField.toolTip = "Hex colour, e.g. #1E5ED1"
        hexField.widthAnchor.constraint(equalToConstant: 84).isActive = true

        let more = NSButton(title: "More Colours…", target: self, action: #selector(showPanel(_:)))
        more.bezelStyle = .rounded
        let infoRow = NSStackView(views: [preview, hexField, more])
        infoRow.spacing = 8

        var swatchRows: [NSView] = []
        for row in 0..<4 {
            let buttons = (0..<8).map { col -> NSView in
                let i = row * 8 + col
                return makeSwatchButton(Self.presets[i], name: nil, side: 24, radius: 5,
                                        tag: i, target: self, action: #selector(presetClicked(_:)))
            }
            let r = NSStackView(views: buttons)
            r.spacing = 4
            swatchRows.append(r)
        }
        let swatches = NSStackView(views: swatchRows)
        swatches.orientation = .vertical
        swatches.spacing = 4

        let stack = NSStackView(views: [wheel, brightnessRow, infoRow, swatches])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        brightnessRow.widthAnchor.constraint(equalTo: swatches.widthAnchor).isActive = true
        view = stack
        load()
        preferredContentSize = stack.fittingSize
    }

    /// Shows `color` in the controls.
    private func load() {
        guard isViewLoaded else { return }
        let c = color.usingColorSpace(.sRGB) ?? .black
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Greys and black have no hue: keep the old one so the marker doesn't jump.
        if s > 0.001 && b > 0.001 { wheel.hue = h }
        if b > 0.001 { wheel.saturation = s }
        wheel.brightness = b
        brightnessSlider.doubleValue = Double(b)
        showSample(c)
    }

    private func showSample(_ c: NSColor) {
        preview.layer?.backgroundColor = c.cgColor
        if hexField.currentEditor() == nil { hexField.stringValue = ColorMath.hex(c) }
    }

    private func emit(_ c: NSColor) {
        emitting = true
        color = c
        emitting = false
        showSample(c)
        onPick?(c)
    }

    private func wheelChanged() {
        // Picking on the wheel at zero brightness would do nothing visible: lift it.
        if wheel.brightness < 0.05 {
            wheel.brightness = 1
            brightnessSlider.doubleValue = 1
        }
        emit(ColorMath.color(h: wheel.hue, s: wheel.saturation, b: wheel.brightness))
    }

    @objc private func brightnessChanged(_ sender: NSSlider) {
        wheel.brightness = CGFloat(sender.doubleValue)
        emit(ColorMath.color(h: wheel.hue, s: wheel.saturation, b: wheel.brightness))
    }

    @objc private func hexEntered(_ sender: NSTextField) {
        guard let c = ColorMath.color(hex: sender.stringValue) else {
            NSSound.beep()
            return
        }
        color = c
        sender.stringValue = ColorMath.hex(c)
        onPick?(c)
    }

    @objc private func presetClicked(_ sender: NSButton) {
        let c = Self.presets[sender.tag]
        color = c
        onPick?(c)
    }

    @objc private func showPanel(_ sender: Any?) {
        let panel = NSColorPanel.shared
        panel.color = color
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.setTarget(self)
        panel.setAction(#selector(panelChanged(_:)))
        panel.orderFront(nil)
    }

    @objc private func panelChanged(_ sender: NSColorPanel) {
        let c = sender.color
        color = c
        onPick?(c)
    }
}
