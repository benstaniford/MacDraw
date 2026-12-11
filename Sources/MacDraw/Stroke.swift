import AppKit

enum Tool: Int, CaseIterable {
    case pen = 0, pencil, eraser

    var name: String {
        switch self {
        case .pen: return "Pen"
        case .pencil: return "Pencil"
        case .eraser: return "Eraser"
        }
    }

    var defaultSize: CGFloat {
        switch self {
        case .pen: return 4
        case .pencil: return 3
        case .eraser: return 24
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
    var points: [StrokePoint] = []

    init(tool: Tool, color: CGColor, size: CGFloat, seed: UInt64) {
        self.tool = tool
        self.color = color
        self.size = size
        self.seed = seed
    }
}

/// One undoable step on the canvas.
enum CanvasItem {
    case stroke(Stroke)
    case clear
}

/// Small deterministic RNG so pencil grain looks identical when strokes are replayed (undo, resize).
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
