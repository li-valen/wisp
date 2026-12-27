import CoreGraphics
import WispHandsCore

/// Where an element from an earlier list is now.
enum ElementPlace: Equatable, Sendable {
    /// As it is in the new list. The number can be another one, because pages often build a row anew.
    case found(ScreenElement)
    /// Something with that name is there, but it need not be the one that was meant.
    case ambiguous
    case gone
}

/// Finds an element of one list in a later one, by its number, kind, name and neighbours. Plain logic.
///
/// The number stands for the app's own object. Pages mostly keep it for one thing, but lists on the Mac use the row that was
/// scrolled out at the top for the one that comes in at the bottom. When both are called "Monday", only what is around them
/// tells the difference.
enum ElementTrack {
    /// Places are cut to what can be seen and rounded, so they may be off by this many points.
    private static let slack = 2.0

    static func find(_ id: ElementID, from old: ElementList, in new: ElementList) -> ElementPlace {
        guard let thing = old.elements.first(where: { $0.id == id }) else { return .gone }
        let candidates = new.elements.filter { isLike(thing, $0) }
        guard !candidates.isEmpty else { return .gone }
        let marks = old.elements.filter { $0.id != id && !$0.name.isEmpty }.map { (mark: $0, away: way(from: thing, to: $0)) }
        // How many of the named neighbours are around a place too.
        let common = { (place: ScreenElement, list: ElementList) in
            marks.filter { mark, away in
                list.elements.contains { isSame(mark, $0) && isClose(way(from: place, to: $0), away) }
            }.count
        }
        let twins = old.elements.filter { $0.id != id && isLike(thing, $0) }.map { common($0, old) }.max() ?? 0
        let ranked = candidates.map { (element: $0, common: common($0, new)) }.sorted { $0.common > $1.common }

        if let same = ranked.first(where: { $0.element.id == id }) {
            let others = ranked.filter { $0.element.id != id }.map(\.common).max() ?? 0
            let isCertain = canTrustNumber(of: thing, now: same.element, from: old, in: new)
                ? same.common >= others || hasKnownNeighbour(same.element, marks, in: new)
                : same.common > max(others, twins)
            return isCertain ? .found(same.element) : .ambiguous
        }
        let (best, next) = (ranked[0], ranked.dropFirst().first?.common ?? 0)
        guard best.common > max(next, twins), hasKnownNeighbour(best.element, marks, in: new) else { return .ambiguous }
        return .found(best.element)
    }

    // MARK: - What the numbers are worth

    /// False if the app gives numbers to other things than before: rows are called something else now, or all have moved the
    /// same way and only this one another.
    private static func canTrustNumber(
        of thing: ScreenElement, now: ScreenElement, from old: ElementList, in new: ElementList
    ) -> Bool {
        let others: [(before: ScreenElement, now: ScreenElement)] = old.elements.compactMap { before in
            guard before.id != thing.id, before.kind == thing.kind,
                  let now = new.elements.first(where: { $0.id == before.id }) else { return nil }
            return (before, now)
        }
        // One alone may be a button that says "Pause" now instead of "Play".
        guard others.filter({ !isLike($0.before, $0.now) }).count < 2 else { return false }
        let ways = others.map { way(from: $0.before, to: $0.now) }
        guard let first = ways.first, ways.count > 1, !isClose(first, .zero),
              ways.allSatisfy({ isClose($0, first) }) else { return true }
        return isClose(way(from: thing, to: now), first)
    }

    /// Whether at least one neighbour is still the very same object and has moved along. Else, with equal names, it may be
    /// another part of the list.
    private static func hasKnownNeighbour(
        _ place: ScreenElement, _ marks: [(mark: ScreenElement, away: CGVector)], in list: ElementList
    ) -> Bool {
        marks.contains { mark, away in
            list.elements.contains { $0.id == mark.id && isSame(mark, $0) && isClose(way(from: place, to: $0), away) }
        }
    }

    // MARK: - Comparing

    private static func isSame(_ one: ScreenElement, _ other: ScreenElement) -> Bool {
        one.kind == other.kind && one.name == other.name
    }

    /// Whether the other could be the element, going by itself alone.
    static func isLike(_ thing: ScreenElement, _ other: ScreenElement) -> Bool {
        isSame(thing, other) || thing.kind == other.kind && thing.id == other.id && !thing.kind.isNamedForGood
    }

    private static func way(from one: ScreenElement, to other: ScreenElement) -> CGVector {
        CGVector(dx: other.frame.minX - one.frame.minX, dy: other.frame.midY - one.frame.midY)
    }

    private static func isClose(_ one: CGVector, _ other: CGVector) -> Bool {
        abs(one.dx - other.dx) <= slack && abs(one.dy - other.dy) <= slack
    }
}

private extension ElementKind {
    /// Not those that are called by what they hold or by a placeholder, which goes away with the first letter. Much like in
    /// HANDS.md's reader.
    var isNamedForGood: Bool {
        switch self {
        case .field, .search, .area, .combo, .password, .popup, .slider, .stepper: return false
        default: return true
        }
    }
}
