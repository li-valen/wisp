import CoreGraphics
import WispHandsCore

/// How far something is from something else, in points. Places are cut to what can be seen, so at the edge of a list only one
/// of the two heights may be right.
struct ElementWay: Equatable, Sendable {
    /// Places are rounded, so they may be off by this many points.
    static let slack = 2.0

    private let left: Double
    private let top: Double
    private let bottom: Double

    init(from one: ScreenElement, to other: ScreenElement) {
        left = other.frame.minX - one.frame.minX
        top = other.frame.minY - one.frame.minY
        bottom = other.frame.maxY - one.frame.maxY
    }

    var down: Double { abs(top) < abs(bottom) ? top : bottom }
    var isNone: Bool { abs(left) <= Self.slack && min(abs(top), abs(bottom)) <= Self.slack }

    func isLike(_ other: ElementWay) -> Bool {
        abs(left - other.left) <= Self.slack
            && (abs(top - other.top) <= Self.slack || abs(bottom - other.bottom) <= Self.slack)
    }

    /// Up instead of down, or, in a row of tabs, left instead of right.
    func isAgainst(_ other: ElementWay) -> Bool {
        let isLevel = abs(down) <= Self.slack && abs(other.down) <= Self.slack
        return !isNone && !other.isNone && (isLevel ? left * other.left < 0 : down * other.down < 0)
    }
}

/// How the elements around one have moved from one list to the next, and so what its number is worth.
///
/// Lists on the Mac use the row that was scrolled out at the top for the one that comes in at the bottom. The rows between them
/// have then moved up, and the reused ones down. Many web pages leave every row in its place and write the next names into them.
/// Both can end with the right name in the wrong row.
struct ElementCrowd {
    enum Verdict: Equatable {
        case trusted
        /// Only if its neighbours say the same.
        case doubtful
        /// It moved as things do that are used again, and its neighbours may have been used again with it.
        case reused
    }

    private struct Other {
        let before: ScreenElement
        let way: ElementWay
        /// Whether it is called something else now.
        let isRenamed: Bool
    }

    /// So many times as many have to move one way, or it is not clear which of two groups stayed and which was used again.
    private static let clearly = 3

    private let thing: ScreenElement
    /// The elements of its kind that are in both lists under the same number, in its column if there are some.
    private let others: [Other]
    /// Whether nothing else had its name, then or now.
    private let isUnique: Bool

    init(of thing: ScreenElement, from old: ElementList, in new: ElementList) {
        let now = Dictionary(new.elements.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let all = old.elements.compactMap { before -> Other? in
            guard before.id != thing.id, before.kind == thing.kind, let now = now[before.id] else { return nil }
            return Other(before: before, way: ElementWay(from: before, to: now), isRenamed: !ElementTrack.isLike(before, now))
        }
        let column = all.filter { abs($0.before.frame.minX - thing.frame.minX) <= ElementWay.slack }
        self.thing = thing
        others = column.count > 1 ? column : all
        isUnique = !thing.name.isEmpty && ![old, new].contains { list in
            list.elements.contains { $0.id != thing.id && ElementTrack.isSame(thing, $0) }
        }
    }

    /// What it is worth that `now` has the number of the thing.
    func verdict(on now: ScreenElement) -> Verdict {
        let own = ElementWay(from: thing, to: now)
        let (renamed, rest) = (others.filter(\.isRenamed), others.filter { !$0.isRenamed })
        let company = rest.filter { $0.way.isLike(own) }.count
        let against = rest.filter { own.isNone ? !$0.way.isNone : $0.way.isAgainst(own) }
        // What is called something else now was certainly used again, and so was what went the same way.
        if !own.isNone, !against.isEmpty, renamed.contains(where: { $0.way.isLike(own) }) { return .reused }
        let unclear = against.filter { one in !renamed.contains { $0.way.isLike(one.way) } }
        if isOutnumbered(by: unclear, own, rest, now) { return .reused }
        // One alone may be a button that says "Pause" now instead of "Play".
        return (company == 0 ? renamed : renamed.filter { $0.way.isLike(own) }).count > 1 ? .doubtful : .trusted
    }

    /// Whether those that moved together another way are the ones that stayed, and this one was used again.
    private func isOutnumbered(by against: [Other], _ own: ElementWay, _ rest: [Other], _ now: ScreenElement) -> Bool {
        let sizes = against.map { one in against.filter { $0.way.isLike(one.way) }.count }
        guard let largest = sizes.max(), let index = sizes.firstIndex(of: largest) else { return false }
        let still = rest.filter(\.way.isNone).map(\.before.frame.midY)
        if own.isNone { return still.isEmpty && isPushedOut(by: against[index].way) }
        // Between two that stood still nothing is scrolled in or out. It was sorted to another place.
        let (upper, lower) = (min(thing.frame.midY, now.frame.midY), max(thing.frame.midY, now.frame.midY))
        if still.contains(where: { $0 < upper }), still.contains(where: { $0 > lower }) { return false }
        // Each went its own way, so the whole list was sorted anew. Only a name of its own is worth something then.
        if largest == 1, against.count > 1, isUnique { return false }
        return rest.filter { $0.way.isLike(own) }.count + 1 < Self.clearly * largest
    }

    /// Whether going along with the others would have taken it out of the list. A row that only stands above a new one stays.
    private func isPushedOut(by way: ElementWay) -> Bool {
        let column = others.map(\.before.frame) + [thing.frame]
        let place = thing.frame.midY + way.down
        return column.allSatisfy { $0.maxY < place } || column.allSatisfy { $0.minY > place }
    }
}
