import AppKit

/// The popover that asks how long a ruler is in real life.
final class RulerPromptController: NSViewController, NSTextFieldDelegate {
    /// Return (true) or Esc (false) was pressed.
    var onDone: ((Bool) -> Void)?

    let field = NSTextField()
    let unitControl = NSSegmentedControl()
    let scaleCheck = NSButton(checkboxWithTitle: "Set scale from this", target: nil, action: nil)

    private(set) var unit: LengthUnit
    /// The distance offered and how it was written. It counts until something else is typed.
    private var offer: (metres: Double, text: String)?
    private let offersScale: Bool

    /// `metres` is the distance to start with, if there is one to suggest.
    init(metres: Double?, unit: LengthUnit, offersScale: Bool) {
        self.unit = unit
        self.offersScale = offersScale
        super.init(nibName: nil, bundle: nil)

        for (i, u) in LengthUnit.allCases.enumerated() {
            unitControl.segmentCount = i + 1
            unitControl.setLabel(u.symbol, forSegment: i)
        }
        unitControl.trackingMode = .selectOne
        unitControl.selectedSegment = unit.rawValue
        unitControl.target = self
        unitControl.action = #selector(unitPicked(_:))
        unitControl.refusesFirstResponder = true
        scaleCheck.refusesFirstResponder = true
        scaleCheck.toolTip = "Work out later distances from this ruler"
        field.placeholderString = "Length"
        field.alignment = .right
        field.delegate = self
        if let metres { show(metres) }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// What was asked for, or nil if the field doesn't hold a distance.
    var answer: (metres: Double, unit: LengthUnit, setsScale: Bool)? {
        let ticked = offersScale && scaleCheck.state == .on
        if let offer, offer.text == field.stringValue { return (offer.metres, unit, ticked) }
        guard let v = RulerFormat.parse(field.stringValue) else { return nil }
        return (v * unit.metres, unit, ticked)
    }

    /// An offered distance is converted; one that has been typed keeps its number.
    func setUnit(_ u: LengthUnit) {
        unit = u
        unitControl.selectedSegment = u.rawValue
        if let offer, offer.text == field.stringValue { show(offer.metres) }
        focus()
    }

    private func show(_ metres: Double) {
        let text = RulerFormat.string(metres / unit.metres)
        offer = (metres, text)
        field.stringValue = text
    }

    /// Gives the field the keyboard, with its number selected.
    func focus() {
        guard isViewLoaded, let win = view.window else { return }
        win.makeKey()
        win.makeFirstResponder(field)
    }

    override func loadView() {
        let title = NSTextField(labelWithString: offersScale || offer != nil ? "Distance" : "How long is this in real life?")
        field.widthAnchor.constraint(equalToConstant: 90).isActive = true
        let row = NSStackView(views: [field, unitControl])
        row.spacing = 8
        scaleCheck.isHidden = !offersScale
        let stack = NSStackView(views: [title, row, scaleCheck])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        view = stack
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        focus()
    }

    @objc private func unitPicked(_ sender: NSSegmentedControl) {
        if let u = LengthUnit(rawValue: sender.selectedSegment) { setUnit(u) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            if answer == nil { NSSound.beep() } else { onDone?(true) }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            onDone?(false)
            return true
        default:
            return false
        }
    }
}
