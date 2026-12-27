import CoreGraphics

/// Decides from what the user does whether they want Wisp to stop: Esc twice, a click, a scroll, or the mouse really
/// moving. A nudge of the desk is not enough.
public struct StopRule: Equatable, Sendable {
    static let escapeSeconds = 1.0
    static let moveSeconds = 0.25
    static let moves = 3
    static let distance = 20.0

    private struct Move: Equatable, Sendable {
        let point: CGPoint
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
        case let .moved(point):
            let moves = recentMoves.filter { input.time - $0.time <= Self.moveSeconds } + [Move(point: point, time: input.time)]
            if moves.count >= Self.moves, Self.extent(of: moves.map(\.point)) >= Self.distance { return (StopRule(), .mouse) }
            return (StopRule(lastEscape: lastEscape, recentMoves: moves), nil)
        }
    }

    /// Call it when Wisp has moved the pointer itself. The user's next move starts from there, and the way between would
    /// look like theirs.
    public func afterOwnMove() -> StopRule {
        StopRule(lastEscape: lastEscape, recentMoves: [])
    }

    /// Across the area the moves cover, so that shaking the mouse back and forth counts too.
    private static func extent(of points: [CGPoint]) -> Double {
        let xs = points.map(\.x), ys = points.map(\.y)
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return 0 }
        return hypot(right - left, bottom - top)
    }
}
