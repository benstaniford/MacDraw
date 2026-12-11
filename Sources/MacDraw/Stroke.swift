import AppKit

enum Tool: Int, CaseIterable {
    // Raw values of the first three are stored in user defaults (size.N), so keep them.
    case pen = 0, pencil, eraser, spray, fill, eyedropper, line, arrow, shape, text, crop

    var name: String {
        switch self {
        case .pen: return "Pen"
        case .pencil: return "Pencil"
        case .eraser: return "Eraser"
        case .spray: return "Spray Can"
        case .fill: return "Fill"
        case .eyedropper: return "Eye Dropper"
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .shape: return "Shapes"
        case .text: return "Text"
        case .crop: return "Crop"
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
        case .fill: return "f"
        case .eyedropper: return "i"
        case .line: return "l"
        case .arrow: return "a"
        case .shape: return "r"
        case .text: return "t"
        case .crop: return "c"
        }
    }

    /// SF Symbol for the palette, or nil when MacDraw draws its own icon.
    var symbol: String? {
        switch self {
        case .pen: return "pencil.tip"
        case .pencil: return "pencil"
        case .eraser: return "eraser"
        case .eyedropper: return "eyedropper"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .shape: return "square.on.circle"
        case .text: return "textformat"
        case .crop: return "crop"
        case .spray, .fill: return nil
        }
    }

    var isFreehand: Bool { [.pen, .pencil, .eraser, .spray].contains(self) }
    var usesThickness: Bool { isFreehand || [.line, .arrow, .shape].contains(self) }
    /// Tools that lay down paint, so can lay it down see-through.
    var usesOpacity: Bool { [.pen, .pencil, .spray, .fill, .line, .arrow, .shape, .text].contains(self) }
    /// One-off tools (eraser toggle, eye dropper, crop) hand back to the last tool like this.
    var isReturnTarget: Bool { ![.eraser, .eyedropper, .crop].contains(self) }
    /// Tools worth starting with at the next launch.
    var isRestorable: Bool { [.pen, .pencil, .spray, .line, .arrow, .shape].contains(self) }

    var defaultSize: CGFloat {
        switch self {
        case .pen: return 4
        case .pencil: return 3
        case .eraser: return 24
        case .spray: return 28
        case .line, .arrow, .shape: return 3
        default: return 4
        }
    }

    var hint: String {
        switch self {
        case .pen, .pencil, .spray: return "hold a pen button to erase"
        case .eraser: return "press E to go back"
        case .fill: return "click an area to fill it"
        case .eyedropper: return "click to pick a colour (or ⌥-click with any tool)"
        case .line, .arrow: return "drag to draw · hold ⇧ to snap to 45°"
        case .shape: return "drag to draw · hold ⇧ for a square or circle"
        case .text: return "click to type · ⌘↩ or click away to finish · Esc cancels"
        case .crop: return "drag around the part to keep · ⌘Z undoes"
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
    var points: [StrokePoint] = []

    init(tool: Tool, color: CGColor, size: CGFloat, seed: UInt64, opacity: CGFloat = 1) {
        self.tool = tool
        self.color = color
        self.size = size
        self.seed = seed
        self.opacity = opacity
    }

    /// The same stroke at full strength, for drawing into a layer that is laid down at `opacity`.
    var solid: Stroke {
        let s = Stroke(tool: tool, color: color, size: size, seed: seed)
        s.points = points
        return s
    }

    /// The area the stroke can touch.
    var bounds: CGRect {
        guard let first = points.first else { return .null }
        var r = CGRect(origin: first.location, size: .zero)
        for p in points { r = r.union(CGRect(origin: p.location, size: .zero)) }
        let pad = size + 4
        return r.insetBy(dx: -pad, dy: -pad)
    }
}

extension CGContext {
    /// Runs `body` so that everything it draws lands as one piece at `opacity`: parts that overlap
    /// each other don't build up. `rect` must hold everything drawn.
    func withOpacity(_ opacity: CGFloat, in rect: CGRect, _ body: () -> Void) {
        guard opacity < 1 else { body(); return }
        saveGState()
        defer { restoreGState() }
        setAlpha(max(0, opacity))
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
    case fill(FillItem)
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
