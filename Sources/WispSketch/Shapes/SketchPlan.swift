import CoreGraphics
import WispVisuals

/// What the parts of a sketch have to know of each other.
struct SketchPlan: Sendable {
    /// Where a picture is that somebody else draws, such as a table of cosets. Nil for all others.
    let drawn: @Sendable (Figure, StageRoom) -> CGRect?
    /// How much further down than usual the name of a stamp stands, in steps of the stage. Stamps next to each other are of different heights, and their
    /// names still stand on one line.
    private let drops: [String: Double]

    init() { (drawn, drops) = ({ _, _ in nil }, [:]) }

    init(_ reel: Reel, _ drawn: @escaping @Sendable (Figure, StageRoom) -> CGRect?) {
        self.drawn = drawn
        let named = reel.still.figures.compactMap { figure -> (id: String, y: Double, size: Double, round: Int)? in
            guard case let .stamp(name, spot, size, _) = figure.form, !figure.label.isEmpty, StampInk.hasNameBelow(name) else { return nil }
            return (figure.id, spot.y, size, reel.stage.round(of: figure.id))
        }
        drops = Dictionary(uniqueKeysWithValues: named.map { stamp in
            // What comes later moves no name that is there.
            let row = named.filter { $0.round <= stamp.round && abs($0.y - stamp.y) <= 0.1 * min($0.size, stamp.size) }
            let low = row.map { $0.y - $0.size / 2 }.min() ?? stamp.y - stamp.size / 2
            return (stamp.id, stamp.y - stamp.size / 2 - low)
        })
    }

    /// In points.
    func drop(_ id: String, _ room: StageRoom) -> CGFloat { (drops[id] ?? 0) * room.scale.height }
}
