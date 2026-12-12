import AppKit

/// The Settings window (⌘, or the cog in the top bar).
final class PreferencesWindowController: NSWindowController {
    var onSmoothingChange: ((Smoothing) -> Void)?

    private(set) var smoothingControl: NSSegmentedControl!

    var smoothing: Smoothing {
        get { Smoothing(rawValue: smoothingControl.selectedSegment) ?? .off }
        set { smoothingControl.selectedSegment = newValue.rawValue }
    }

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 110),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        build(in: window)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func build(in window: NSWindow) {
        let label = NSTextField(labelWithString: "Stroke smoothing:")
        smoothingControl = NSSegmentedControl(labels: Smoothing.allCases.map(\.name), trackingMode: .selectOne,
                                              target: self, action: #selector(smoothingChanged(_:)))
        smoothingControl.selectedSegment = Smoothing.off.rawValue
        smoothingControl.toolTip = "Steadies wobbly lines from the tablet"

        let hint = NSTextField(wrappingLabelWithString:
            "Steadies wobbly lines from the pen, pencil, eraser and spray. Higher is steadier but trails the pen more.")
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = 340

        let row = NSStackView(views: [label, smoothingControl])
        row.spacing = 8
        let stack = NSStackView(views: [row, hint])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
    }

    @objc func smoothingChanged(_ sender: Any?) {
        onSmoothingChange?(smoothing)
    }
}
