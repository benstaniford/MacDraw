import AppKit

enum Tool: Int, CaseIterable {
    // Raw values are stored in user defaults (size.N, tool), so keep them. Declaration order is
    // the order of the palette and the Tools menu.
    case pen = 0, pencil = 1, eraser = 2, spray = 3, highlighter = 12, fill = 4, eyedropper = 5, line = 6,
         arrow = 7, ruler = 13, shape = 8, text = 9, crop = 10, select = 11

    var name: String {
        switch self {
        case .pen: return "Pen"
        case .pencil: return "Pencil"
        case .eraser: return "Eraser"
        case .spray: return "Spray Can"
        case .highlighter: return "Highlighter"
        case .fill: return "Fill"
        case .eyedropper: return "Eye Dropper"
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .ruler: return "Ruler"
        case .shape: return "Shapes"
        case .text: return "Text"
        case .crop: return "Crop"
        case .select: return "Select"
        }
    }

    /// The single key that picks the tool. Handled by the canvas, not the menu, so it never
    /// steals typing from text fields.
    var shortcut: String {
        switch self {
        case .pen: return "b"
        case .pencil: return "n"
        case .eraser: return "e"
        case .spray: return "s"
        case .highlighter: return "h"
        case .fill: return "f"
        case .eyedropper: return "i"
        case .line: return "l"
        case .arrow: return "a"
        case .ruler: return "d"
        case .shape: return "r"
        case .text: return "t"
        case .crop: return "c"
        case .select: return "m"
        }
    }

    /// SF Symbol for the palette, or nil when MacDraw draws its own icon.
    var symbol: String? {
        switch self {
        case .pen: return "pencil.tip"
        case .pencil: return "pencil"
        case .eraser: return "eraser"
        case .eyedropper: return "eyedropper"
        case .highlighter: return "highlighter"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .ruler: return "ruler"
        case .shape: return "square.on.circle"
        case .text: return "textformat"
        case .crop: return "crop"
        case .select: return "rectangle.dashed"
        case .spray, .fill: return nil
        }
    }

    var isFreehand: Bool { [.pen, .pencil, .eraser, .spray, .highlighter].contains(self) }
    var usesThickness: Bool { isFreehand || [.line, .arrow, .ruler, .shape].contains(self) }
    /// Tools that lay down paint, so can lay it down see-through.
    var usesOpacity: Bool { [.pen, .pencil, .spray, .fill, .line, .arrow, .ruler, .shape, .text].contains(self) }
    /// Freehand painting tools, where paint can build up during a stroke.
    var usesFlow: Bool { [.pen, .pencil, .spray].contains(self) }
    /// One-off tools (eraser toggle, eye dropper, crop, select) hand back to the last tool like this.
    var isReturnTarget: Bool { ![.eraser, .eyedropper, .crop, .select].contains(self) }
    /// Tools worth starting with at the next launch.
    var isRestorable: Bool { [.pen, .pencil, .spray, .highlighter, .line, .arrow, .ruler, .shape].contains(self) }

    /// The highlighter is always this see-through; it has no opacity setting.
    static let highlighterOpacity: CGFloat = 0.5
    /// The highlighter's colour until another is picked for it.
    static let highlighterYellow = NSColor(srgbRed: 1, green: 0.9, blue: 0, alpha: 1)

    var defaultSize: CGFloat {
        switch self {
        case .pen: return 4
        case .pencil: return 3
        case .eraser: return 24
        case .spray: return 28
        case .highlighter: return 18
        case .line, .arrow, .ruler, .shape: return 3
        default: return 4
        }
    }

    var hint: String {
        switch self {
        case .pen, .pencil, .spray: return "hold a pen button to erase"
        case .eraser: return "press E to go back"
        case .highlighter: return "drag to highlight · hold ⇧ for a straight line (snaps to 45°)"
        case .fill: return "click an area to fill it"
        case .eyedropper: return "click to pick a colour (or ⌥-click with any tool)"
        case .line, .arrow: return "drag to draw · hold ⇧ to snap to 45° · drag it or its ends to change it · Esc fixes it"
        case .ruler: return "drag to measure · hold ⇧ to snap to 45° · drag it or its ends to change it · click it to retype the distance"
        case .shape: return "drag to draw · hold ⇧ for a square or circle · drag it or its handles to change it · Esc fixes it"
        case .text: return "click to type · ⌘↩ or click away to finish · click it to retype, drag to move"
        case .crop: return "drag around the part to keep · ⌘Z undoes"
        case .select: return "drag to select · drag it to move, handles to scale (⇧ keeps shape) · ⌫ deletes · Esc drops"
        }
    }
}

/// Shape of the Pen's tip. Nibs are flat, so strokes across them are thick and along them thin.
enum PenTip: Int, CaseIterable {
    case round = 0, calligraphy, calligraphyLeft, flatNib

    var name: String {
        switch self {
        case .round: return "Round"
        case .calligraphy: return "Calligraphy ╱"
        case .calligraphyLeft: return "Calligraphy ╲"
        case .flatNib: return "Flat Nib"
        }
    }

    /// Direction of the flat nib, in radians, in y-down canvas coordinates. Nil for a round tip.
    var nibAngle: CGFloat? {
        switch self {
        case .round: return nil
        case .calligraphy: return -CGFloat.pi / 4 // runs up and to the right on screen
        case .calligraphyLeft: return CGFloat.pi / 4
        case .flatNib: return 0
        }
    }
}

/// What the Pencil draws with.
enum PencilKind: Int, CaseIterable {
    case graphite = 0, charcoal, chalk, pastel

    var name: String {
        switch self {
        case .graphite: return "Graphite"
        case .charcoal: return "Charcoal"
        case .chalk: return "Chalk"
        case .pastel: return "Pastel"
        }
    }
}

struct StrokePoint {
    var location: CGPoint
    var pressure: CGFloat
}

final class Stroke {
    let tool: Tool
    let color: CGColor
    let size: CGFloat
    let seed: UInt64
    /// The whole stroke is laid down at this opacity, so where it crosses itself it doesn't darken.
    let opacity: CGFloat
    /// How much paint each dab lays down, 0...1. Below 1, going back over a spot during the stroke
    /// builds it up, up to the stroke's opacity.
    let flow: CGFloat
    /// Only used by the pen.
    let penTip: PenTip
    /// Only used by the pencil.
    let pencilKind: PencilKind
    var points: [StrokePoint] = []

    init(tool: Tool, color: CGColor, size: CGFloat, seed: UInt64, opacity: CGFloat = 1, flow: CGFloat = 1,
         penTip: PenTip = .round, pencilKind: PencilKind = .graphite) {
        self.tool = tool
        self.color = color
        self.size = size
        self.seed = seed
        self.opacity = opacity
        self.flow = flow
        self.penTip = penTip
        self.pencilKind = pencilKind
    }

    /// The same stroke at full opacity (flow kept), for drawing into a layer that is laid down at `opacity`.
    var solid: Stroke {
        let s = Stroke(tool: tool, color: color, size: size, seed: seed, flow: flow, penTip: penTip,
                       pencilKind: pencilKind)
        s.points = points
        return s
    }

    /// Drawn live into its own layer: see-through, or building up with flow.
    var needsLayer: Bool { opacity < 1 || flow < 1 }

    /// How the stroke lands on the drawing: the highlighter multiplies, so ink under it stays dark.
    var blendMode: CGBlendMode { tool == .highlighter ? .multiply : .normal }

    /// The area the stroke can touch.
    var bounds: CGRect {
        guard let first = points.first else { return .null }
        var r = CGRect(origin: first.location, size: .zero)
        for p in points { r = r.union(CGRect(origin: p.location, size: .zero)) }
        // Pastel is 1.6 times the size wide and its streaks reach 0.75 of that from the centre.
        let pad = size * 1.25 + 4
        return r.insetBy(dx: -pad, dy: -pad)
    }
}

extension CGContext {
    /// Runs `body` so that everything it draws lands as one piece at `opacity`: parts that overlap
    /// each other don't build up. `rect` must hold everything drawn. The piece lands with `blend`.
    func withOpacity(_ opacity: CGFloat, in rect: CGRect, blend: CGBlendMode = .normal, _ body: () -> Void) {
        guard opacity < 1 || blend != .normal else { body(); return }
        saveGState()
        defer { restoreGState() }
        setAlpha(max(0, min(opacity, 1)))
        setBlendMode(blend)
        beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
        body()
        endTransparencyLayer()
    }
}

/// One undoable step on the canvas.
enum CanvasItem {
    case stroke(Stroke)
    case shape(ShapeItem)
    case text(TextItem)
    /// A distance marked with the Ruler tool.
    case ruler(RulerItem)
    case fill(FillItem)
    /// A picture pasted, dropped or opened.
    case image(ImageItem)
    /// Part of the drawing lifted with the Select tool and put down elsewhere, scaled, or deleted.
    case move(MoveItem)
    /// The shape, text or ruler placed just before, changed while it was still editable.
    case edit(EditableItem)
    /// Keep only this rect (in points), moved to the top left.
    case crop(CGRect)
    case clear
}

/// Small deterministic RNG so pencil grain and spray look identical when strokes are replayed.
struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0...1
    mutating func unit() -> CGFloat {
        CGFloat(next() >> 11) / CGFloat(UInt64(1) << 53)
    }

    /// -1...1
    mutating func signed() -> CGFloat {
        unit() * 2 - 1
    }
}
