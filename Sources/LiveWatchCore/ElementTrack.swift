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
/// The number stands for the app's own object, and an app may use that for another thing: see `ElementCrowd`. When both are
/// called "Monday", only what is around them tells the difference.
enum ElementTrack {
    static func find(_ id: ElementID, from old: ElementList, in new: ElementList) -> ElementPlace {
        guard let thing = old.elements.first(where: { $0.id == id }) else { return .gone }
        let candidates = new.elements.filter { isLike(thing, $0) }
        guard !candidates.isEmpty else { return .gone }
        let marks = ElementMarks(around: thing, in: old, comparedWith: new)
        let twins = old.elements.filter { $0.id != id && isLike(thing, $0) }.map { marks.count(around: $0, in: old) }.max() ?? 0
        let ranked = candidates.map { (element: $0, common: marks.count(around: $0, in: new)) }
            .sorted { $0.common > $1.common }

        if let same = ranked.first(where: { $0.element.id == id }) {
            let others = ranked.filter { $0.element.id != id }.map(\.common).max() ?? 0
            let isCertain: Bool = switch ElementCrowd(of: thing, from: old, in: new).verdict(on: same.element) {
            case .trusted: same.common >= others || marks.hasKnown(around: same.element, in: new)
            case .doubtful: same.common > max(others, twins) && marks.hasMost(around: same.element, in: new)
            case .reused: false
            }
            return isCertain ? .found(same.element) : .ambiguous
        }
        let (best, next) = (ranked[0], ranked.dropFirst().first?.common ?? 0)
        guard best.common > max(next, twins), marks.hasKnown(around: best.element, in: new) else { return .ambiguous }
        return .found(best.element)
    }

    static func isSame(_ one: ScreenElement, _ other: ScreenElement) -> Bool {
        one.kind == other.kind && one.name == other.name
    }

    /// Whether the other could be the element, going by itself alone.
    static func isLike(_ thing: ScreenElement, _ other: ScreenElement) -> Bool {
        isSame(thing, other) || thing.kind == other.kind && thing.id == other.id && !thing.kind.isNamedForGood
    }
}

/// What stood around an element, to know it by.
private struct ElementMarks {
    /// The nearest ones.
    private static let most = 8

    private struct Mark {
        let element: ScreenElement
        let away: ElementWay
        /// From the middle of the thing down to its own.
        let down: Double
        /// Heights between which it could be seen: those of its column.
        let heights: ClosedRange<Double>
    }

    private let marks: [Mark]

    /// Without those that have no name, or its own: another "Monday" next to it is there again wherever there are many. For a row
    /// only other rows of its list count, if there are any: a sidebar and a toolbar stay as they are, whatever becomes of it.
    init(around thing: ScreenElement, in old: ElementList, comparedWith new: ElementList) {
        let all = old.elements.filter { $0.id != thing.id && !$0.name.isEmpty && !ElementTrack.isSame($0, thing) }
        let list = all.filter { $0.kind == thing.kind && abs($0.frame.minX - thing.frame.minX) <= ElementWay.slack }
        marks = (list.isEmpty ? all : list)
            .sorted { Self.distance($0, thing) < Self.distance($1, thing) }
            .prefix(Self.most)
            .map { mark in
                let column = (old.elements + new.elements).filter {
                    $0.kind == mark.kind && abs($0.frame.minX - mark.frame.minX) <= ElementWay.slack
                }
                let (top, bottom) = (column.map(\.frame.minY).min(), column.map(\.frame.maxY).max())
                return Mark(
                    element: mark, away: ElementWay(from: thing, to: mark), down: mark.frame.midY - thing.frame.midY,
                    heights: (top ?? mark.frame.minY)...(bottom ?? mark.frame.maxY)
                )
            }
    }

    /// How many of them are around that place too.
    func count(around place: ScreenElement, in list: ElementList) -> Int {
        marks.filter { mark in Self.isThere(mark, around: place, in: list) }.count
    }

    /// Whether most of those that could be seen there are.
    func hasMost(around place: ScreenElement, in list: ElementList) -> Bool {
        let inSight = marks.filter { $0.heights.contains(place.frame.midY + $0.down) }
        return inSight.filter { Self.isThere($0, around: place, in: list) }.count * 2 > inSight.count
    }

    /// Whether at least one of them is still the very same object and has moved along. Else, with equal names, it may be
    /// another part of the list.
    func hasKnown(around place: ScreenElement, in list: ElementList) -> Bool {
        marks.contains { mark in Self.isThere(mark, around: place, in: list) { $0.id == mark.element.id } }
    }

    private static func isThere(
        _ mark: Mark, around place: ScreenElement, in list: ElementList, _ fits: (ScreenElement) -> Bool = { _ in true }
    ) -> Bool {
        list.elements.contains {
            fits($0) && ElementTrack.isSame(mark.element, $0) && ElementWay(from: place, to: $0).isLike(mark.away)
        }
    }

    private static func distance(_ one: ScreenElement, _ other: ScreenElement) -> Double {
        hypot(one.frame.midX - other.frame.midX, one.frame.midY - other.frame.midY)
    }
}

extension ElementKind {
    /// Not those that are called by what they hold or by a placeholder, which goes away with the first letter. Much like in
    /// HANDS.md's reader.
    var isNamedForGood: Bool {
        switch self {
        case .field, .search, .area, .combo, .password, .popup, .slider, .stepper: return false
        default: return true
        }
    }
}
