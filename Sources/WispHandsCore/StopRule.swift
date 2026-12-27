import CoreGraphics

/// Decides from what the user does whether they want Wisp to stop: Esc twice, a click, a scroll, or the mouse really
/// moving. A nudge of the desk is not enough.
public struct StopRule: Equatable, Sendable {
    static let escapeSeconds = 1.0
    static let moveSeconds = 0.25
    static let moves = 3
    static let distance = 20.0

    private struct Move: Equatable, Sendable {
        let way: CGVector
        let time: Double
    }

    private let lastEscape: Double?
    private let recentMoves: [Move]

    public init() {
        self.init(lastEscape: nil, recentMoves: [])
    }

    private init(lastEscape: Double?, recentMoves: [Move]) {
        self.lastEscape = lastEscape
        self.recentMoves = recentMoves
    }

    /// The rule for the next event, and why to stop if this one was enough.
    public func seeing(_ input: SeenInput) -> (StopRule, StopReason?) {
        switch input.kind {
        case .button, .scrolled: return (StopRule(), .mouse)
        case .escape:
            if let lastEscape, input.time - lastEscape <= Self.escapeSeconds { return (StopRule(), .escape) }
            return (StopRule(lastEscape: input.time, recentMoves: recentMoves), nil)
        case let .moved(way):
            let moves = recentMoves.filter { input.time - $0.time <= Self.moveSeconds } + [Move(way: way, time: input.time)]
            if moves.count >= Self.moves, Self.extent(of: moves.map(\.way)) >= Self.distance { return (StopRule(), .mouse) }
            return (StopRule(lastEscape: lastEscape, recentMoves: moves), nil)
        }
    }

    /// Across the area the moves cover, so that shaking the mouse back and forth counts too.
    private static func extent(of ways: [CGVector]) -> Double {
        let points = ways.reduce(into: [CGPoint.zero]) { points, way in
            let last = points[points.count - 1]
            points.append(CGPoint(x: last.x + way.dx, y: last.y + way.dy))
        }
        let xs = points.map(\.x), ys = points.map(\.y)
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return 0 }
        return hypot(right - left, bottom - top)
    }
}
