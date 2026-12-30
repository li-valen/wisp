/// Which look has which name. It begins with a board that somebody has read, and learns what a move or the reader makes certain.
struct LookBook: Sendable {
    struct Entry: Sendable { let name: String, look: CellLook }

    /// What a cell is by its look.
    struct Reading: Equatable, Sendable {
        /// The nearest name, nil if nothing is near enough.
        let name: String?
        let distance: Double
        /// How much farther the next other name is.
        let margin: Double
        let isSure: Bool
    }

    /// Farther than this it is something new.
    static let far = 0.34
    private static let same = 0.02, mostOfOne = 14

    private(set) var entries: [Entry] = []
    /// Whether the ground says something, as for a lamp or a tile that is still covered. On a chessboard it does not: everything stands on light and dark fields.
    let groundCounts: Bool
    /// How close the two things come that are hardest to tell apart. Letters in the same disc differ little, and tiles of another color much.
    private(set) var gap = 0.4
    private static let gaps = 0.03...0.4

    /// - Parameter isPainted: Colors that mean something are looked at elsewhere.
    init(_ cells: [Entry], isPainted: Bool = false) {
        self = cells.reduce(LookBook(entries: [], groundCounts: !isPainted && Self.doesGroundCount(cells))) { $0.learning($1.name, $1.look) }
    }

    private init(entries: [Entry], groundCounts: Bool) { (self.entries, self.groundCounts) = (entries, groundCounts) }

    /// The ground says nothing if the same thing stands on different ones again and again, and everything can be told apart without it.
    private static func doesGroundCount(_ cells: [Entry]) -> Bool {
        let groups = Dictionary(grouping: cells, by: \.name), firsts = groups.compactMap(\.value.first)
        guard firsts.filter({ $0.look.ink >= 6 }).count > 1 else { return true }
        let areAlike = firsts.indices.contains { one in
            firsts.indices.contains { other in
                one < other && firsts[one].look.difference(to: firsts[other].look) < 0.02 && firsts[one].look.ground.distance(to: firsts[other].look.ground) > 45
            }
        }
        if areAlike { return true }
        var (different, all) = (0, 0)
        for group in groups.values {
            for one in group.dropFirst() {
                all += 1
                if one.look.ground.distance(to: group[0].look.ground) > 45 { different += 1 }
            }
        }
        return different * 4 < all || all == 0
    }

    func distance(_ one: CellLook, _ other: CellLook) -> Double {
        one.difference(to: other) + (groundCounts ? one.groundDifference(to: other) * 0.8 : 0)
    }

    func reading(_ look: CellLook) -> Reading {
        var best: [String: Double] = [:]
        for entry in entries {
            let distance = distance(look, entry.look)
            if distance < best[entry.name] ?? .infinity { best[entry.name] = distance }
        }
        guard let first = best.min(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else { return Reading(name: nil, distance: 1, margin: 0, isSure: false) }
        let next = best.filter { $0.key != first.key }.values.min() ?? 1
        let margin = next - first.value, isKnown = first.value <= Self.far
        return Reading(name: isKnown ? first.key : nil, distance: first.value, margin: margin, isSure: isKnown && margin > gap * 0.3)
    }

    /// How far it is from everything that has this name.
    func distance(_ look: CellLook, to name: String) -> Double? { entries.filter { $0.name == name }.map { distance(look, $0.look) }.min() }

    /// The same book with one more look for a name, unless it knows that one.
    func learning(_ name: String, _ look: CellLook) -> LookBook {
        let own = entries.filter { $0.name == name }
        guard !own.contains(where: { distance(look, $0.look) < Self.same }) else { return self }
        let kept = own.count < Self.mostOfOne ? entries : entries.filter { $0.name != name } + own.dropFirst()
        var next = LookBook(entries: kept + [Entry(name: name, look: look)], groundCounts: groundCounts)
        let nearest = entries.lazy.filter { $0.name != name }.map { distance(look, $0.look) }.min() ?? 1
        next.gap = min(gap, max(nearest, Self.gaps.lowerBound))
        return next
    }
}
