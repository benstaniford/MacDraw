import AppKit

/// The column of tool buttons down the left of the window, two to a row.
final class ToolPalette: NSView {
    static let width: CGFloat = 84

    var onSelect: ((Tool) -> Void)?
    var selected: Tool = .pen {
        didSet { refresh() }
    }
    private var buttons: [NSButton] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        var rows: [[NSView]] = []
        var row: [NSView] = []
        for t in Tool.allCases {
            let b = NSButton(image: Icons.image(for: t), target: self, action: #selector(clicked(_:)))
            b.tag = t.rawValue
            b.isBordered = false
            b.imageScaling = .scaleNone
            b.refusesFirstResponder = true
            b.toolTip = "\(t.name) (\(t.shortcut.uppercased()))"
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
