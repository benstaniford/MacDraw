import AppKit

/// The bar across the top of the window: colour, line thickness, options for the current tool,
/// and the undo / clear / save buttons and drag tile.
final class TopBar: NSObject, NSComboBoxDelegate {
    private(set) var view: NSStackView!
    private let canvas: CanvasView

    private var colorButton: NSButton!
    private var thicknessGroup: NSStackView!
    private var sizeSlider: NSSlider!
    private var sizeLabel: NSTextField!
    private(set) var strengthButton: NSButton!
    private var optionGroups: [Tool: NSView] = [:]
    private var penTipPopup: NSPopUpButton!
    private var pencilKindPopup: NSPopUpButton!
    private var shapePopup: NSPopUpButton!
    private var fillStylePopup: NSPopUpButton!
    private var arrowPopup: NSPopUpButton!
    private var rulerUnitPopup: NSPopUpButton!
    private var fontPopup: NSPopUpButton!
    private var fontSizeBox: NSComboBox!
    private var styleControl: NSSegmentedControl!
    private var tolerancePopup: NSPopUpButton!

    private let colorPicker = ColorPickerController()
    private let popover = NSPopover()
    let strength = StrengthController()
    private let strengthPopover = NSPopover()

    /// One-click colours, in two rows.
    static let swatches: [(String, NSColor)] = [
        ("Black", rgb(0, 0, 0)), ("Grey", rgb(127, 127, 127)), ("Dark Red", rgb(136, 0, 21)),
        ("Red", rgb(237, 28, 36)), ("Orange", rgb(255, 127, 39)), ("Yellow", rgb(255, 242, 0)),
        ("Green", rgb(34, 177, 76)), ("Turquoise", rgb(0, 162, 232)), ("Indigo", rgb(63, 72, 204)),
        ("Purple", rgb(163, 73, 164)),
        ("White", rgb(255, 255, 255)), ("Light Grey", rgb(195, 195, 195)), ("Brown", rgb(185, 122, 87)),
        ("Rose", rgb(255, 174, 201)), ("Gold", rgb(255, 201, 14)), ("Cream", rgb(239, 228, 176)),
        ("Lime", rgb(181, 230, 29)), ("Sky Blue", rgb(153, 217, 234)), ("Slate Blue", rgb(112, 146, 190)),
        ("Lavender", rgb(200, 191, 231)),
    ]

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }

    static let thicknessPresets = [1, 2, 3, 5, 8, 12, 20, 32]
    static let fontSizes = [8, 10, 12, 14, 18, 24, 32, 48, 64, 96]

    init(canvas: CanvasView, dragTile: DragTile, target: AnyObject,
         undo: Selector, clear: Selector, save: Selector, settings: Selector) {
        self.canvas = canvas
        super.init()
        build(dragTile: dragTile, target: target, undo: undo, clear: clear, save: save, settings: settings)
    }

    // MARK: - Building

    private func build(dragTile: DragTile, target: AnyObject, undo: Selector, clear: Selector, save: Selector,
                       settings: Selector) {
        colorButton = NSButton(image: Icons.colorChip(.black), target: self, action: #selector(showColors(_:)))
        colorButton.isBordered = false
        colorButton.imagePosition = .imageOnly
        colorButton.refusesFirstResponder = true
        colorButton.toolTip = "Colour: click for a colour wheel and more swatches"

        // Thickness: presets, slider, readout.
        let thicknessPopup = NSPopUpButton(frame: .zero, pullsDown: true)
        thicknessPopup.addItem(withTitle: "")
        thicknessPopup.item(at: 0)?.image = NSImage(systemSymbolName: "line.3.horizontal",
                                                     accessibilityDescription: "Line thickness")
        for w in Self.thicknessPresets {
            let item = NSMenuItem(title: "\(w) px", action: nil, keyEquivalent: "")
            item.image = Icons.lineSample(width: CGFloat(w))
            item.tag = w
            thicknessPopup.menu?.addItem(item)
        }
        thicknessPopup.target = self
        thicknessPopup.action = #selector(thicknessPicked(_:))
        thicknessPopup.refusesFirstResponder = true
        thicknessPopup.toolTip = "Line thickness"

        sizeSlider = NSSlider(value: 4, minValue: 1, maxValue: 100, target: self, action: #selector(sliderChanged(_:)))
        sizeSlider.refusesFirstResponder = true
        sizeSlider.toolTip = "Thickness ( [ thinner · ] thicker )"
        sizeSlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        let preferred = sizeSlider.widthAnchor.constraint(equalToConstant: 110)
        preferred.priority = .defaultLow
        preferred.isActive = true
        sizeSlider.setContentCompressionResistancePriority(.init(200), for: .horizontal)

        sizeLabel = NSTextField(labelWithString: "4 px")
        sizeLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        sizeLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true

        thicknessGroup = NSStackView(views: [thicknessPopup, sizeSlider, sizeLabel])
        thicknessGroup.spacing = 6

        // Opacity and flow: a compact readout that opens a popover with their sliders.
        strengthButton = NSButton(title: "100%", image: NSImage(systemSymbolName: "circle.lefthalf.filled",
                                                                 accessibilityDescription: "Opacity and flow") ?? NSImage(),
                                  target: self, action: #selector(showStrength(_:)))
        strengthButton.imagePosition = .imageLeading
        strengthButton.isBordered = false
        strengthButton.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        strengthButton.refusesFirstResponder = true
        strengthButton.toolTip = "Opacity and flow: click to change ( 1–9, 0 for opacity · ⇧1–9, ⇧0 for flow )"
        strength.onOpacity = { [weak self] v in self?.canvas.opacity = v }
        strength.onFlow = { [weak self] v in self?.canvas.flow = v }

        // Options for particular tools.
        penTipPopup = popup(PenTip.allCases.map { ($0.name, $0.rawValue, Icons.brushSample(tip: $0)) },
                            action: #selector(penTipPicked(_:)), tip: "Pen tip (or hold the Pen button)")
        optionGroups[.pen] = group([penTipPopup])
        pencilKindPopup = popup(PencilKind.allCases.map { ($0.name, $0.rawValue, Icons.pencilSample(kind: $0)) },
                                action: #selector(pencilKindPicked(_:)), tip: "Pencil medium (or hold the Pencil button)")
        optionGroups[.pencil] = group([pencilKindPopup])
        // Just the sample stroke on the button, so the top bar still fits the narrowest window;
        // the names are in the menu.
        for p in [penTipPopup!, pencilKindPopup!] {
            p.imagePosition = .imageOnly
            p.widthAnchor.constraint(equalToConstant: 84).isActive = true
        }

        shapePopup = popup(ShapeKind.pickable.map { ($0.name, $0.rawValue, Icons.shape($0)) },
                           action: #selector(shapePicked(_:)), tip: "Shape")
        for item in shapePopup.itemArray {
            if let k = ShapeKind(rawValue: item.tag), let meaning = k.meaning {
                item.toolTip = "Flowchart: \(meaning)"
            }
        }
        fillStylePopup = popup(FillStyle.allCases.map { ($0.name, $0.rawValue, NSImage?.none) },
                               action: #selector(fillStylePicked(_:)), tip: "Outline or fill")
        optionGroups[.shape] = group([shapePopup, fillStylePopup])

        arrowPopup = popup(ArrowHeads.allCases.map { ($0.name, $0.rawValue, NSImage?.none) },
                           action: #selector(arrowPicked(_:)), tip: "Arrowheads")
        optionGroups[.arrow] = group([arrowPopup])

        rulerUnitPopup = popup(LengthUnit.allCases.map { ($0.symbol, $0.rawValue, NSImage?.none) },
                               action: #selector(rulerUnitPicked(_:)), tip: "Unit for distances")
        optionGroups[.ruler] = group([rulerUnitPopup])

        let families = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }
        fontPopup = popup(families.enumerated().map { ($0.element, $0.offset, NSImage?.none) },
                          action: #selector(fontPicked(_:)), tip: "Font")
        fontPopup.widthAnchor.constraint(equalToConstant: 160).isActive = true

        fontSizeBox = NSComboBox()
        fontSizeBox.addItems(withObjectValues: Self.fontSizes.map { "\($0)" })
        fontSizeBox.numberOfVisibleItems = Self.fontSizes.count
        fontSizeBox.completes = false
        fontSizeBox.target = self
        fontSizeBox.action = #selector(fontSizeEntered(_:))
        fontSizeBox.delegate = self
        fontSizeBox.toolTip = "Font size ( [ smaller · ] larger )"
        fontSizeBox.widthAnchor.constraint(equalToConstant: 62).isActive = true

        let bold = NSImage(systemSymbolName: "bold", accessibilityDescription: "Bold") ?? NSImage()
        let italic = NSImage(systemSymbolName: "italic", accessibilityDescription: "Italic") ?? NSImage()
        styleControl = NSSegmentedControl(images: [bold, italic], trackingMode: .selectAny,
                                          target: self, action: #selector(styleChanged(_:)))
        styleControl.setToolTip("Bold", forSegment: 0)
        styleControl.setToolTip("Italic", forSegment: 1)
        styleControl.refusesFirstResponder = true
        optionGroups[.text] = group([fontPopup, fontSizeBox, styleControl])

        tolerancePopup = popup(FillTolerance.allCases.map { ($0.name, $0.rawValue, NSImage?.none) },
                               action: #selector(tolerancePicked(_:)),
                               tip: "How different a colour can be and still get filled")
        optionGroups[.fill] = group([tolerancePopup])

        let options = NSStackView(views: Array(optionGroups.values))
        options.spacing = 8

        // Right-hand side.
        let undoButton = iconButton("arrow.uturn.backward", "Undo (⌘Z)", target, undo)
        let clearButton = iconButton("trash", "Clear the canvas (⌘⌫), can be undone", target, clear)
        let saveButton = iconButton("square.and.arrow.down", "Save to ~/GraphicsTab (⌘S)", target, save)
        let settingsButton = iconButton("gearshape", "Settings (⌘,)", target, settings)

        let dragLabel = NSTextField(labelWithString: "Drag →")
        dragLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        dragLabel.textColor = .secondaryLabelColor
        dragTile.canvas = canvas
        dragTile.widthAnchor.constraint(equalToConstant: 64).isActive = true
        dragTile.heightAnchor.constraint(equalToConstant: 40).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)

        let stack = NSStackView(views: [
            colorButton, swatchGrid(), verticalLine(), thicknessGroup, strengthButton, options, spacer,
            undoButton, clearButton, saveButton, settingsButton, verticalLine(), dragLabel, dragTile,
        ])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
        stack.setCustomSpacing(4, after: colorButton)
        stack.setCustomSpacing(14, after: thicknessGroup)
        stack.setCustomSpacing(14, after: strengthButton)
        view = stack
    }

    private func swatchGrid() -> NSView {
        let half = Self.swatches.count / 2
        let rows = [0, 1].map { row -> NSView in
            let buttons = (0..<half).map { col -> NSView in
                let i = row * half + col
                let (name, color) = Self.swatches[i]
                return makeSwatchButton(color, name: name, side: 13, radius: 2.5, tag: i,
                                        target: self, action: #selector(swatchClicked(_:)))
            }
            let r = NSStackView(views: buttons)
            r.spacing = 2
            return r
        }
        let grid = NSStackView(views: rows)
        grid.orientation = .vertical
        grid.spacing = 2
        return grid
    }

    private func popup(_ items: [(String, Int, NSImage?)], action: Selector, tip: String) -> NSPopUpButton {
        let p = NSPopUpButton(frame: .zero, pullsDown: false)
        for (title, tag, image) in items {
            p.addItem(withTitle: title)
            p.lastItem?.tag = tag
            p.lastItem?.image = image
        }
        p.target = self
        p.action = action
        p.refusesFirstResponder = true
        p.toolTip = tip
        return p
    }

    private func group(_ views: [NSView]) -> NSStackView {
        let g = NSStackView(views: views)
        g.spacing = 6
        g.isHidden = true
        return g
    }

    private func iconButton(_ symbol: String, _ tip: String, _ target: AnyObject, _ action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip) ?? NSImage()
        let b = NSButton(image: image, target: target, action: action)
        b.bezelStyle = .rounded
        b.refusesFirstResponder = true
        b.toolTip = tip
        return b
    }

    private func verticalLine() -> NSView {
        let line = NSBox()
        line.boxType = .separator
        line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        line.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return line
    }

    // MARK: - Showing the canvas state

    func sync() {
        let t = canvas.tool
        colorButton.image = Icons.colorChip(canvas.color)
        if popover.isShown { colorPicker.color = canvas.color }

        thicknessGroup.isHidden = !t.usesThickness
        let size = canvas.currentSize
        sizeSlider.doubleValue = Double(size)
        sizeLabel.stringValue = "\(Int(size.rounded())) px"

        strengthButton.isHidden = !t.usesOpacity
        strengthButton.title = Self.strengthReadout(opacity: canvas.opacity, flow: t.usesFlow ? canvas.flow : 1)
        strength.show(opacity: canvas.opacity, flow: canvas.flow, flowShown: t.usesFlow)
        if strengthPopover.isShown && !t.usesOpacity { strengthPopover.performClose(nil) }

        for (tool, g) in optionGroups { g.isHidden = tool != t }
        penTipPopup.selectItem(withTag: canvas.penTip.rawValue)
        pencilKindPopup.selectItem(withTag: canvas.pencilKind.rawValue)
        shapePopup.selectItem(withTag: canvas.shapeKind.rawValue)
        fillStylePopup.selectItem(withTag: canvas.fillStyle.rawValue)
        arrowPopup.selectItem(withTag: canvas.arrowHeads.rawValue)
        rulerUnitPopup.selectItem(withTag: canvas.rulerUnit.rawValue)
        tolerancePopup.selectItem(withTag: canvas.fillTolerance.rawValue)

        let style = canvas.textStyle
        fontPopup.selectItem(withTitle: style.family)
        if fontSizeBox.currentEditor() == nil {
            fontSizeBox.stringValue = String(format: "%g", Double(style.size))
        }
        styleControl.setSelected(style.bold, forSegment: 0)
        styleControl.setSelected(style.italic, forSegment: 1)
    }

    // MARK: - Actions

    private func pick(_ color: NSColor) {
        canvas.color = color
        if canvas.tool == .eraser { canvas.tool = canvas.lastDrawingTool }
    }

    @objc private func showColors(_ sender: NSButton) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        colorPicker.onPick = { [weak self] c in self?.pick(c) }
        colorPicker.color = canvas.color
        popover.contentViewController = colorPicker
        popover.behavior = .transient
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    @objc private func swatchClicked(_ sender: NSButton) {
        pick(Self.swatches[sender.tag].1)
        canvas.takeFocus()
    }

    @objc private func thicknessPicked(_ sender: NSPopUpButton) {
        if let w = sender.selectedItem?.tag, w > 0 { canvas.currentSize = CGFloat(w) }
        canvas.takeFocus()
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        canvas.currentSize = CGFloat(sender.doubleValue.rounded())
    }

    @objc private func penTipPicked(_ sender: NSPopUpButton) {
        if let tip = PenTip(rawValue: sender.selectedTag()) { canvas.penTip = tip }
        canvas.takeFocus()
    }

    @objc private func pencilKindPicked(_ sender: NSPopUpButton) {
        if let kind = PencilKind(rawValue: sender.selectedTag()) { canvas.pencilKind = kind }
        canvas.takeFocus()
    }

    static func percent(_ v: CGFloat) -> String { "\(Int((v * 100).rounded()))%" }

    /// "30%" for opacity, or "30% · 50%" when the flow is turned down too.
    static func strengthReadout(opacity: CGFloat, flow: CGFloat) -> String {
        flow < 1 ? "\(percent(opacity)) · \(percent(flow))" : percent(opacity)
    }

    @objc private func showStrength(_ sender: NSButton) {
        if strengthPopover.isShown {
            strengthPopover.performClose(nil)
            return
        }
        strengthPopover.contentViewController = strength
        strengthPopover.behavior = .transient
        strengthPopover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    @objc private func shapePicked(_ sender: NSPopUpButton) {
        if let k = ShapeKind(rawValue: sender.selectedTag()) { canvas.shapeKind = k }
        canvas.takeFocus()
    }

    @objc private func fillStylePicked(_ sender: NSPopUpButton) {
        if let f = FillStyle(rawValue: sender.selectedTag()) { canvas.fillStyle = f }
        canvas.takeFocus()
    }

    @objc private func arrowPicked(_ sender: NSPopUpButton) {
        if let a = ArrowHeads(rawValue: sender.selectedTag()) { canvas.arrowHeads = a }
        canvas.takeFocus()
    }

    @objc private func rulerUnitPicked(_ sender: NSPopUpButton) {
        if let u = LengthUnit(rawValue: sender.selectedTag()) { canvas.rulerUnit = u }
        canvas.takeFocus()
    }

    @objc private func tolerancePicked(_ sender: NSPopUpButton) {
        if let t = FillTolerance(rawValue: sender.selectedTag()) { canvas.fillTolerance = t }
        canvas.takeFocus()
    }

    @objc private func fontPicked(_ sender: NSPopUpButton) {
        if let family = sender.titleOfSelectedItem { canvas.textStyle.family = family }
        canvas.takeFocus()
    }

    private func setFontSize(_ text: String) {
        if let v = Double(text.trimmingCharacters(in: .whitespaces)), v >= 4, v <= 500 {
            canvas.textStyle.size = CGFloat(v)
        } else {
            NSSound.beep()
            sync()
        }
    }

    @objc private func fontSizeEntered(_ sender: NSComboBox) {
        setFontSize(sender.stringValue)
        canvas.takeFocus()
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        guard let v = fontSizeBox.objectValueOfSelectedItem as? String else { return }
        setFontSize(v)
        canvas.takeFocus()
    }

    @objc private func styleChanged(_ sender: NSSegmentedControl) {
        canvas.textStyle.bold = sender.isSelected(forSegment: 0)
        canvas.textStyle.italic = sender.isSelected(forSegment: 1)
        canvas.takeFocus()
    }
}

/// The popover behind the opacity readout: an Opacity slider, and a Flow slider for the freehand tools.
final class StrengthController: NSViewController {
    var onOpacity: ((CGFloat) -> Void)?
    var onFlow: ((CGFloat) -> Void)?

    let opacitySlider = NSSlider()
    let flowSlider = NSSlider()
    private let opacityLabel = NSTextField(labelWithString: "100%")
    private let flowLabel = NSTextField(labelWithString: "100%")
    private var flowRow: NSView!

    override func loadView() {
        let opacityRow = row("Opacity", opacitySlider, opacityLabel, CanvasView.opacityRange,
                             tip: "How see-through each stroke is ( keys 1–9 for 10–90%, 0 for solid )",
                             action: #selector(opacityChanged(_:)))
        flowRow = row("Flow", flowSlider, flowLabel, CanvasView.flowRange,
                      tip: "How much paint one pass lays down: lower builds up as you go over it ( ⇧1–9, ⇧0 for full )",
                      action: #selector(flowChanged(_:)))
        let stack = NSStackView(views: [opacityRow, flowRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        view = stack
    }

    private func row(_ title: String, _ slider: NSSlider, _ readout: NSTextField, _ range: ClosedRange<CGFloat>,
                     tip: String, action: Selector) -> NSView {
        let name = NSTextField(labelWithString: title)
        name.widthAnchor.constraint(equalToConstant: 52).isActive = true
        slider.minValue = Double(range.lowerBound * 100)
        slider.maxValue = Double(range.upperBound * 100)
        slider.doubleValue = 100
        slider.target = self
        slider.action = action
        slider.refusesFirstResponder = true
        slider.toolTip = tip
        slider.widthAnchor.constraint(equalToConstant: 140).isActive = true
        readout.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        readout.widthAnchor.constraint(equalToConstant: 38).isActive = true
        let r = NSStackView(views: [name, slider, readout])
        r.spacing = 6
        return r
    }

    func show(opacity: CGFloat, flow: CGFloat, flowShown: Bool) {
        _ = view
        opacitySlider.doubleValue = Double(opacity * 100)
        opacityLabel.stringValue = TopBar.percent(opacity)
        flowSlider.doubleValue = Double(flow * 100)
        flowLabel.stringValue = TopBar.percent(flow)
        flowRow.isHidden = !flowShown
    }

    @objc private func opacityChanged(_ sender: NSSlider) {
        onOpacity?(CGFloat(sender.doubleValue.rounded()) / 100)
    }

    @objc private func flowChanged(_ sender: NSSlider) {
        onFlow?(CGFloat(sender.doubleValue.rounded()) / 100)
    }
}
