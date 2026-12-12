import AppKit

/// The column of tool buttons down the left of the window, two to a row.
final class ToolPalette: NSView {
    static let width: CGFloat = 84

    var onSelect: ((Tool) -> Void)?
    var onSelectPenTip: ((PenTip) -> Void)?
    var onSelectPencilKind: ((PencilKind) -> Void)?
    var selected: Tool = .pen {
        didSet { refresh() }
    }
    /// Shown ticked in the hold-down menus.
    var penTip: PenTip = .round
    var pencilKind: PencilKind = .graphite
    private var buttons: [ToolButton] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        var rows: [[NSView]] = []
        var row: [NSView] = []
        for t in Tool.allCases {
            let b = ToolButton(image: Icons.image(for: t), target: self, action: #selector(clicked(_:)))
            b.tag = t.rawValue
            if [.pen, .pencil].contains(t) {
                b.variantMenu = { [weak self] in self?.variantMenu(for: t) }
            }
            b.isBordered = false
            b.imageScaling = .scaleNone
            b.refusesFirstResponder = true
            b.toolTip = "\(t.name) (\(t.shortcut.uppercased()))"
                + (b.variantMenu == nil ? "" : " · hold for \(t == .pen ? "tips" : "charcoal, chalk, pastel")")
            b.setAccessibilityLabel(t.name)
            b.wantsLayer = true
            b.layer?.cornerRadius = 6
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 32).isActive = true
            b.heightAnchor.constraint(equalToConstant: 32).isActive = true
            buttons.append(b)
            row.append(b)
            if row.count == 2 {
                rows.append(row)
                row = []
            }
        }
        if !row.isEmpty {
            row.append(NSGridCell.emptyContentView)
            rows.append(row)
        }

        let grid = NSGridView(views: rows)
        grid.rowSpacing = 4
        grid.columnSpacing = 4
        grid.translatesAutoresizingMaskIntoConstraints = false
        addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            grid.centerXAnchor.constraint(equalTo: centerXAnchor),
        ])
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func clicked(_ sender: NSButton) {
        if let t = Tool(rawValue: sender.tag) { onSelect?(t) }
    }

    /// The menu a held-down tool button opens: pen tips or pencil media. Nil for other tools.
    func variantMenu(for tool: Tool) -> NSMenu? {
        let menu = NSMenu(title: tool.name)
        menu.autoenablesItems = false
        func add(_ title: String, _ image: NSImage, _ tag: Int, _ on: Bool, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.image = image
            item.tag = tag
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        switch tool {
        case .pen:
            for tip in PenTip.allCases {
                add(tip.name, Icons.brushSample(tip: tip), tip.rawValue, tip == penTip, #selector(penTipPicked(_:)))
            }
        case .pencil:
            for kind in PencilKind.allCases {
                add(kind.name, Icons.pencilSample(kind: kind), kind.rawValue, kind == pencilKind,
                    #selector(pencilKindPicked(_:)))
            }
        default:
            return nil
        }
        return menu
    }

    @objc private func penTipPicked(_ sender: NSMenuItem) {
        if let tip = PenTip(rawValue: sender.tag) { onSelectPenTip?(tip) }
    }

    @objc private func pencilKindPicked(_ sender: NSMenuItem) {
        if let kind = PencilKind(rawValue: sender.tag) { onSelectPencilKind?(kind) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    private func refresh() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for b in buttons {
                let on = b.tag == selected.rawValue
                b.layer?.backgroundColor = on
                    ? NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
                    : NSColor.clear.cgColor
                b.contentTintColor = on ? .controlAccentColor : .labelColor
                b.state = on ? .on : .off
            }
        }
    }
}

/// A palette button. Tools with variants open a menu of them when the button is held down,
/// right-clicked or control-clicked; a quick click just picks the tool.
final class ToolButton: NSButton {
    static let holdDelay: TimeInterval = 0.35

    var variantMenu: (() -> NSMenu?)? {
        didSet { needsDisplay = true }
    }

    override func mouseDown(with event: NSEvent) {
        guard variantMenu != nil, let window else {
            super.mouseDown(with: event)
            return
        }
        if event.modifierFlags.contains(.control) {
            showVariants()
            return
        }
        highlight(true)
        let deadline = Date(timeIntervalSinceNow: Self.holdDelay)
        while true {
            guard let e = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: deadline,
                                           inMode: .eventTracking, dequeue: true) else {
                // Still held: offer the variants.
                highlight(false)
                showVariants()
                return
            }
            if e.type == .leftMouseUp {
                highlight(false)
                if bounds.contains(convert(e.locationInWindow, from: nil)) {
                    sendAction(action, to: target)
                }
                return
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if variantMenu != nil {
            showVariants()
        } else {
            super.rightMouseDown(with: event)
        }
    }

    func showVariants() {
        guard let menu = variantMenu?() else { return }
        let top = isFlipped ? bounds.minY : bounds.maxY
        menu.popUp(positioning: nil, at: NSPoint(x: bounds.maxX + 4, y: top), in: self)
    }

    /// A small corner triangle says the button holds more options.
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard variantMenu != nil else { return }
        let b = bounds
        let bottom = isFlipped ? b.maxY - 3 : b.minY + 3
        let up: CGFloat = isFlipped ? -5 : 5
        let tri = NSBezierPath()
        tri.move(to: NSPoint(x: b.maxX - 3, y: bottom))
        tri.line(to: NSPoint(x: b.maxX - 8, y: bottom))
        tri.line(to: NSPoint(x: b.maxX - 3, y: bottom + up))
        tri.close()
        (contentTintColor ?? .labelColor).withAlphaComponent(0.7).setFill()
        tri.fill()
    }
}
