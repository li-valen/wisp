import CoreGraphics

/// Where tikz-cd puts the objects of a diagram, in units of 1em, to find out whether an arrow runs through one of them.
///
/// The board leads an arrow around an object that is in its way. TikZ does not: the composite of two maps in a row would lie on
/// top of both, with its label on the object in the middle. The rows and columns of tikz-cd are closer together than those of a
/// board, so what is clear on the board has to be found anew here.
struct TikzGrid {
    /// An arrow that leaves its straight line. Positive degrees bend it to the left of someone who walks along it.
    struct Bend: Equatable {
        let degrees: Int
        var looseness = 1.0

        fileprivate func mirrored() -> Bend { Bend(degrees: -degrees, looseness: looseness) }
    }

    static let straight = Bend(degrees: 0)
    /// What is tried for an arrow that cannot run straight. The first one also clears the labels of the maps along the row, the
    /// next one still fits under another row.
    private static let usual = [Bend(degrees: 45), Bend(degrees: 30), Bend(degrees: 60)]
    /// For wide or tall objects. None is so loose for its angle that the curve gets a point.
    private static let loose = [1.5, 2].map { Bend(degrees: 60, looseness: $0) } + [2, 2.5, 3, 3.5, 4].map { Bend(degrees: 75, looseness: $0) }
        + [4, 5, 6].map { Bend(degrees: 90, looseness: $0) }

    /// The usual distances of tikz-cd, and the room that it leaves around an object: 1ex to the sides, 0.85ex above and below.
    private static let columnGap: CGFloat = 2.4, rowGap: CGFloat = 1.8
    private static let sideRoom: CGFloat = 0.43, room: CGFloat = 0.37
    /// From an arrow to the room around an object that it passes.
    private static let clearance: CGFloat = 0.2
    /// The length of the handles of a bend with looseness 1, as a part of the distance between its ends.
    private static let handle: CGFloat = 0.3915

    private let middles: [CGPoint]
    private let boxes: [CGRect]

    /// `places` are without empty rows and columns. `sizes` are those on the board, with type of the size `em`.
    init(rows: [Int], cols: [Int], sizes: [DiagramLabelSize], em: CGFloat) {
        func largest(_ tracks: [Int], _ size: (DiagramLabelSize) -> CGFloat, plus room: CGFloat) -> [CGFloat] {
            (0 ... (tracks.max() ?? 0)).map { track in (zip(tracks, sizes).filter { $0.0 == track }.map { size($0.1) }.max() ?? 0) / em + room }
        }
        /// Tracks as wide as what is in them, with the same gap between each two.
        func centers(before: [CGFloat], after: [CGFloat], gap: CGFloat) -> [CGFloat] {
            before.indices.dropFirst().reduce(into: [0]) { $0.append(($0.last ?? 0) + after[$1 - 1] + gap + before[$1]) }
        }
        let halves = largest(cols, { $0.width / 2 }, plus: Self.sideRoom)
        let xs = centers(before: halves, after: halves, gap: Self.columnGap)
        let ys = centers(before: largest(rows, \.ascent, plus: Self.room), after: largest(rows, \.descent, plus: Self.room), gap: Self.rowGap)
        let middles = zip(rows, cols).map { CGPoint(x: xs[$1], y: ys[$0]) }
        self.middles = middles
        boxes = zip(middles, sizes).map { middle, size in
            CGRect(x: middle.x - size.width / em / 2, y: middle.y - size.ascent / em, width: size.width / em, height: size.height / em)
                .insetBy(dx: -Self.sideRoom, dy: -Self.room)
        }
    }

    /// The bend that keeps an arrow clear of the objects between its ends: the one it has if that does, or else one to the side
    /// where the board has it. Only an arrow for which no bend was asked may go to the other side, before it swings out far.
    func bend(from: Int, to: Int, asked: Bend, isLeft: Bool) -> Bend {
        guard !isClear(asked, from, to) else { return asked }
        func turned(_ bends: [Bend], left: Bool) -> [Bend] { left ? bends : bends.map { $0.mirrored() } }
        let steeper = Self.usual.filter { $0.degrees > abs(asked.degrees) }
        let isFree = asked == Self.straight
        let near = turned(steeper, left: isLeft) + (isFree ? turned(Self.usual, left: !isLeft) : [])
        let far = turned(Self.loose, left: isLeft)
        return (near + far + (isFree ? turned(Self.loose, left: !isLeft) : [])).first { isClear($0, from, to) } ?? far.last ?? asked
    }

    private func isClear(_ bend: Bend, _ from: Int, _ to: Int) -> Bool {
        let line = DiagramObstacle(route(bend, from, to).points, radius: 0)
        return boxes.indices.allSatisfy { index in
            index == from || index == to || line.separation(from: boxes[index], limit: Self.clearance) >= Self.clearance
        }
    }

    /// The way of `\arrow[bend left=...]`, which starts and ends where its direction crosses the edge of an object.
    private func route(_ bend: Bend, _ from: Int, _ to: Int) -> DiagramRoute {
        let (along, angle) = ((middles[to] - middles[from]).unit, CGFloat(bend.degrees) * .pi / 180)
        let (out, home) = (along * cos(angle) + along.turnedLeft * sin(angle), along * -cos(angle) + along.turnedLeft * sin(angle))
        let (start, end) = (edge(of: from, towards: out), edge(of: to, towards: home))
        let reach = (end - start).norm * Self.handle * CGFloat(bend.looseness)
        return DiagramRoute(cubic: start, start + out * reach, end + home * reach, end, pieces: 32)
    }

    private func edge(of object: Int, towards direction: CGPoint) -> CGPoint {
        let (middle, box) = (middles[object], boxes[object])
        let sideways = (direction.x > 0 ? box.maxX - middle.x : middle.x - box.minX) / max(abs(direction.x), 0.001)
        let upright = (direction.y > 0 ? box.maxY - middle.y : middle.y - box.minY) / max(abs(direction.y), 0.001)
        return middle + direction * min(sideways, upright)
    }
}
