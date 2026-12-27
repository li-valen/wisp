import CoreGraphics

/// A map that can be drawn, with everything about it that follows from the grid alone. So nothing here changes when a
/// column gets wider, and little when an object arrives.
struct DiagramLink {
    enum Path: Equatable {
        case direct
        case loop(LoopSide, level: Int)
        /// From the end of one exact row to the start of a later one, around everything between.
        case connecting
    }

    let map: MathBoard.Map
    /// Positions of the ends among the objects.
    let from: Int
    let to: Int
    let label: DiagramLabelSize?
    /// The wave of an isomorphism, or nil for any other map.
    let sign: DiagramLabelSize?
    let path: Path
    /// 1 puts the label to the left of someone who walks along the arrow, -1 to the right.
    let side: CGFloat
    /// The maps with the same pair of ends and the same bend share a path, side by side, in this order.
    let lane: Int
    let lanes: Int

    /// 1 when the arrow runs from the earlier object to the later one. Lanes are counted from that arrow's left.
    var way: CGFloat { from <= to ? 1 : -1 }
    var pair: DiagramPair { DiagramPair(from: from, to: to, bend: CGFloat(map.bend) * way) }
}

/// The ends of a map in either order, with its bend as seen from the earlier object.
struct DiagramPair: Hashable {
    let first: Int
    let second: Int
    let bend: CGFloat

    init(from: Int, to: Int, bend: CGFloat) {
        (first, second) = (min(from, to), max(from, to))
        self.bend = bend
    }

    func hasSameEnds(as other: DiagramPair) -> Bool { first == other.first && second == other.second }
}

/// Where a loop sits on its object.
enum LoopSide: CaseIterable {
    case top, bottom, right, left

    var out: CGPoint {
        switch self {
        case .top: return CGPoint(x: 0, y: -1)
        case .bottom: return CGPoint(x: 0, y: 1)
        case .right: return CGPoint(x: 1, y: 0)
        case .left: return CGPoint(x: -1, y: 0)
        }
    }
}

/// Works out the links of a diagram in the order of its maps.
struct DiagramLinker {
    let diagram: MathBoard
    let cells: [DiagramCells.Cell]
    let typesetter: any DiagramTypesetter

    private struct Ends {
        let map: MathBoard.Map
        let from: Int
        let to: Int
        var pair: DiagramPair { DiagramPair(from: from, to: to, bend: from <= to ? CGFloat(map.bend) : -CGFloat(map.bend)) }
    }

    static let sign = #"\sim"#
    private static let signs: Set<String> = [sign, #"\cong"#, #"\simeq"#, "∼", "~", "≅", "≃"]

    func links() -> [DiagramLink] {
        let places = Dictionary(diagram.objects.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ends = diagram.maps.compactMap { map -> Ends? in
            guard let from = places[map.from], let to = places[map.to] else { return nil }
            return Ends(map: map, from: from, to: to)
        }
        let groups = Dictionary(grouping: ends.indices, by: { ends[$0].pair })
        let loops = loopPaths(ends)
        return ends.indices.map { index in
            let end = ends[index]
            let group = groups[end.pair] ?? [index]
            let isLoop = end.from == end.to
            let isConnecting = !isLoop && group.count == 1 && connects(end, among: ends)
            // "\\sim" as a label says what the kind iso says, and looks the same.
            let isSign = Self.signs.contains(end.map.latex) && end.map.kind != .equal
            let lane = isLoop ? 0 : group.firstIndex(of: index) ?? 0
            return DiagramLink(
                map: end.map, from: end.from, to: end.to,
                label: end.map.latex.isEmpty || isSign ? nil : typesetter.safeSize(end.map.latex, as: .map),
                sign: isSign || end.map.kind == .iso ? typesetter.safeSize(Self.sign, as: .sign) : nil,
                path: loops[index].map { .loop($0.side, level: $0.level) } ?? (isConnecting ? .connecting : .direct),
                side: side(of: end, lane: lane, of: isLoop ? 1 : group.count, among: ends), lane: lane, lanes: isLoop ? 1 : group.count
            )
        }
    }

    // MARK: The connecting map

    /// Whether the map goes from the end of a row to the start of a lower one, at least two columns back.
    private func connects(_ ends: Ends, among all: [Ends]) -> Bool {
        let (from, to) = (cells[ends.from], cells[ends.to])
        guard ends.map.bend == 0, to.row > from.row, to.col <= from.col - 2 else { return false }
        let (above, below) = (cells.filter { $0.row == from.row }, cells.filter { $0.row == to.row })
        return above.count > 1 && below.count > 1 && above.allSatisfy { $0.col <= from.col } && below.allSatisfy { $0.col >= to.col }
    }

    // MARK: Sides of labels

    private func side(of ends: Ends, lane: Int, of lanes: Int, among all: [Ends]) -> CGFloat {
        if let side = ends.map.side { return side == .left ? 1 : -1 }
        guard ends.from != ends.to else { return 1 }
        let way: CGFloat = ends.from <= ends.to ? 1 : -1
        if lanes > 1 { return (lane < lanes - 1 ? 1 : -1) * way }
        if ends.map.bend != 0 { return ends.map.bend > 0 ? 1 : -1 }
        let others = Set(all.map(\.pair).filter { $0.hasSameEnds(as: ends.pair) && $0.bend != 0 }.map { $0.bend > 0 })
        if others.count == 1 { return (others.contains(true) ? -1 : 1) * way }
        return outerSide(of: ends)
    }

    /// The side that faces away from the rest of the diagram, as far as it was known when the map arrived.
    private func outerSide(of ends: Ends) -> CGFloat {
        let known = max(ends.map.objectsBefore ?? cells.count, ends.from + 1, ends.to + 1)
        if isOneOfManyUpright(ends, known: known) { return cells[ends.to].row > cells[ends.from].row ? 1 : -1 }
        let places = cells.prefix(known).map(\.place)
        let middle = places.reduce(.zero, +) * (1 / CGFloat(max(places.count, 1)))
        let (from, to) = (cells[ends.from].place, cells[ends.to].place)
        let left = (to - from).unit.turnedLeft
        let lean = left.dot(middle - from)
        guard abs(lean) < 0.05 else { return lean > 0 ? -1 : 1 }
        // In the middle, labels go above, or to the right of an upright arrow. A single column has them on its left.
        guard abs(left.y) < 0.05 else { return left.y < 0 ? 1 : -1 }
        let isSingle = Set(cells.prefix(known).map(\.col)).count == 1
        return (left.x > 0) != isSingle ? 1 : -1
    }

    /// Whether the map is one of three or more that run side by side between two rows. All of these have their labels on the
    /// same side, to the right, or the one on the left would break the pattern of the row.
    private func isOneOfManyUpright(_ ends: Ends, known: Int) -> Bool {
        let (from, to) = (cells[ends.from], cells[ends.to])
        guard from.col == to.col, from.row != to.row else { return false }
        let columns = [from.row, to.row].map { row in Set(cells.prefix(known).filter { $0.row == row }.map(\.col)) }
        return columns[0].intersection(columns[1]).count > 2
    }

    // MARK: Loops

    /// Each loop takes the first side of its object on which no arrow leaves or arrives.
    private func loopPaths(_ ends: [Ends]) -> [Int: (side: LoopSide, level: Int)] {
        ends.indices.filter { ends[$0].from == ends[$0].to }.reduce(into: [:]) { loops, index in
            let object = ends[index].from
            let taken = loops.filter { ends[$0.key].from == object }.map(\.value.side)
            let used = ends.flatMap { directions(of: $0, at: object, among: ends) } + taken.map(\.out)
            func room(_ side: LoopSide) -> CGFloat { used.map { acos(max(-1, min(1, $0.dot(side.out)))) }.min() ?? .pi }
            let widest = LoopSide.allCases.max { room($0) < room($1) } ?? .top
            let side = LoopSide.allCases.first { room($0) > .pi * 0.28 } ?? widest
            loops[index] = (side, taken.filter { $0 == side }.count)
        }
    }

    /// Where a map touches an object, seen from the middle of it.
    private func directions(of ends: Ends, at object: Int, among all: [Ends]) -> [CGPoint] {
        guard ends.from != ends.to, ends.from == object || ends.to == object else { return [] }
        let isStart = ends.from == object
        guard !connects(ends, among: all) else { return [CGPoint(x: isStart ? 1 : -1, y: 0)] }
        let straight = (cells[isStart ? ends.to : ends.from].place - cells[object].place).unit
        // A bend to the left leaves further to the left and arrives from there.
        return [straight.turned(by: CGFloat(ends.map.bend) * 0.45 * (isStart ? -1 : 1))]
    }
}
