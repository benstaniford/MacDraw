import CoreGraphics

/// How much freehand strokes are steadied, to take the wobble out of cheap tablets.
enum Smoothing: Int, CaseIterable {
    // Stored in user defaults, so keep the raw values.
    case off = 0, low, medium, high

    var name: String {
        switch self {
        case .off: return "Off"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    /// How far each smoothed point moves towards the pen, 0...1. 1 follows the pen exactly.
    var weight: CGFloat {
        switch self {
        case .off: return 1
        case .low: return 0.5
        case .medium: return 0.3
        case .high: return 0.15
        }
    }
}

/// Steadies a stroke as it is drawn: each point is pulled only part of the way towards the pen
/// (a moving average), so jitter cancels out. Works point by point, so the stroke can still be
/// drawn live. Pressure is passed straight through.
struct StrokeSmoother {
    let smoothing: Smoothing
    private var last: CGPoint?

    /// Gap between the points `finish` adds to catch up with the pen.
    static let catchUpSpacing: CGFloat = 2

    init(_ smoothing: Smoothing) {
        self.smoothing = smoothing
    }

    /// The smoothed point for the pen's next sample.
    mutating func add(_ raw: StrokePoint) -> StrokePoint {
        guard let prev = last else {
            last = raw.location
            return raw
        }
        let w = smoothing.weight
        let p = CGPoint(x: prev.x + (raw.location.x - prev.x) * w,
                        y: prev.y + (raw.location.y - prev.y) * w)
        last = p
        return StrokePoint(location: p, pressure: raw.pressure)
    }

    /// Points that take the smoothed stroke on to where the pen lifted, since smoothing lags
    /// behind the pen. The last one is `raw` itself. Empty if there is no gap to close.
    mutating func finish(to raw: StrokePoint) -> [StrokePoint] {
        guard let prev = last, smoothing != .off else { return [] }
        let d = hypot(raw.location.x - prev.x, raw.location.y - prev.y)
        guard d >= 0.5 else { return [] }
        let n = Int((d / Self.catchUpSpacing).rounded(.up))
        last = raw.location
        return (1...n).map { i in
            if i == n { return raw }
            let t = CGFloat(i) / CGFloat(n)
            return StrokePoint(location: CGPoint(x: prev.x + (raw.location.x - prev.x) * t,
                                                 y: prev.y + (raw.location.y - prev.y) * t),
                               pressure: raw.pressure)
        }
    }
}
