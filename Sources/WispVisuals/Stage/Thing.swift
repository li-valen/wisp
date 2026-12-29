/// Something on a stage with a name. `@put` makes one, and sending the same id again replaces it.
public struct Thing: Equatable, Sendable, Identifiable {
    public let id: String
    public let shape: ThingShape
    /// "" for none. May hold `$...$`.
    public let label: String
    public let look: Look
    /// The color it got when it arrived, so that nothing changes color because something else came or went.
    public internal(set) var tint: Tint

    /// What is called red is red, whatever ink Claude has written.
    public init(id: String, shape: ThingShape, label: String = "", look: Look = Look()) {
        let look = Tint.named(in: label).map(look.tinted) ?? look
        (self.id, self.shape, self.label, self.look) = (id, shape, label, look)
        tint = look.tint ?? .ink
    }

    /// Whether one reads a number off the axes of a plot because of it. What only has places, such as lines, circles and words, is a drawing, and axes behind that say nothing. Nor
    /// does a number without a name, which nobody sees: others are made with it.
    var isMeasured: Bool {
        switch shape {
        case let .formula(formula, nil): return !label.isEmpty || !formula.names.isDisjoint(with: FormulaWords.variables)
        case .formula, .pair, .equation, .area, .bars, .matrix, .span: return true
        case let .arrow(from, _): return from.map { $0.constant == .origin } ?? true
        case .line, .path, .polygon, .blob, .circle, .angle, .text, .stamp: return false
        }
    }
}

/// How Claude asked for a thing to look. All of it is optional.
public struct Look: Equatable, Sendable {
    public let tint: Tint?
    public let isDashed: Bool
    /// For what is only there to compare with.
    public let isFaint: Bool
    /// On the second plot, if the board has one.
    public let isBelow: Bool

    public init(tint: Tint? = nil, isDashed: Bool = false, isFaint: Bool = false, isBelow: Bool = false) {
        (self.tint, self.isDashed, self.isFaint, self.isBelow) = (tint, isDashed, isFaint, isBelow)
    }

    func tinted(_ tint: Tint) -> Look { Look(tint: tint, isDashed: isDashed, isFaint: isFaint, isBelow: isBelow) }
}

/// The markers of Wisp's paper. Raw values are the words of the stream.
public enum Tint: String, CaseIterable, Sendable {
    case coral, sage, lilac, apricot, ink
    /// What things are called, see NamedTint.swift. Nothing gets one of these by itself, and Claude is not told of them.
    case red, orange, yellow, green, blue, indigo, violet, purple, pink, brown, black, gray, white

    /// The order in which things get one by themselves, which are also the ones that Claude is told of.
    static let turns: [Tint] = [.coral, .sage, .lilac, .apricot]
}

/// A place as it is written: `1,2`, the name of a thing, or something like `u+2v` or `T(u)`.
public struct Place: Equatable, Sendable {
    enum Value: Equatable, Sendable { case pair(Formula, Formula), named(Formula) }

    public let source: String
    let value: Value
    /// Where that is, unless it depends on something.
    var constant: Spot? {
        guard case let .pair(across, up) = value, let x = across.constant, let y = up.constant else { return nil }
        return Spot(x, y)
    }
    /// As two numbers, and not by the name of something.
    var isWritten: Bool { if case .pair = value { true } else { false } }

    var names: Set<String> {
        switch value {
        case let .pair(across, up): return across.names.union(up.names)
        case let .named(formula): return formula.names
        }
    }
}

/// `0..2pi`
public struct StageSpan: Equatable, Sendable {
    let from: Formula, to: Formula

    var source: String { from.source + ".." + to.source }
    var names: Set<String> { from.names.union(to.names) }
}

/// Where the top of a bar meets the curve.
public enum BarRule: String, CaseIterable, Sendable { case left, mid, right }

/// What a thing is, as it was written. Each case but the first three is named after its word in the stream.
public enum ThingShape: Equatable, Sendable {
    /// `h 0.1` is a number, `f x^2-1` a curve, `s u+v` a dot. Which one follows from the names in it.
    case formula(Formula, over: StageSpan?)
    /// `P 1,2` is a dot, `c cos(t),sin(t)` a path, `F -y,x` a field of arrows.
    case pair(Formula, Formula, over: StageSpan?)
    /// `x^2+y^2=1`, as the left side minus the right.
    case equation(Formula)
    /// Without a start it begins at the origin.
    case arrow(from: Place?, to: Place)
    case line([Place]), path([Place]), polygon([Place]), blob([Place])
    case circle(center: Place, radius: Formula)
    case angle(Place, at: Place, Place)
    /// Between a curve and the axis, or between two curves.
    case area(Formula, Formula?, over: StageSpan)
    case bars(Formula, over: StageSpan, count: Formula, rule: BarRule)
    case text(Place)
    /// A linear map by its rows. It carries everything that was put before it.
    case matrix(Formula, Formula, Formula, Formula)
    /// All multiples of a vector.
    case span(Place)
    case stamp(String, Place, size: Formula?)

    /// Everything it refers to on the board. x, y and t are among them where it uses them.
    var names: Set<String> {
        switch self {
        case let .formula(formula, span): return formula.names.union(span?.names ?? [])
        case let .pair(across, up, span): return across.names.union(up.names).union(span?.names ?? [])
        case let .equation(formula): return formula.names
        case let .arrow(from, to): return to.names.union(from?.names ?? [])
        case let .line(places), let .path(places), let .polygon(places), let .blob(places): return Self.names(of: places)
        case let .circle(center, radius): return center.names.union(radius.names)
        case let .angle(first, corner, last): return Self.names(of: [first, corner, last])
        case let .area(top, bottom, span): return top.names.union(bottom?.names ?? []).union(span.names)
        case let .bars(formula, span, count, _): return formula.names.union(span.names).union(count.names)
        case let .text(place), let .span(place): return place.names
        case let .matrix(a, b, c, d): return [a, b, c, d].reduce(into: []) { $0.formUnion($1.names) }
        case let .stamp(_, place, size): return place.names.union(size?.names ?? [])
        }
    }

    private static func names(of places: [Place]) -> Set<String> { places.reduce(into: []) { $0.formUnion($1.names) } }

    /// Whether it would be wrong with other units across than up: a wheel would be an egg, and three, four, five no such triangle.
    var isGeometry: Bool {
        switch self {
        case .polygon, .blob, .angle, .circle: return true
        case let .path(places), let .line(places): return places.count > 3 && places.first?.source == places.last?.source
        case let .equation(formula): return formula.names.isSuperset(of: [FormulaWords.across, FormulaWords.up])
        case let .pair(across, up, _): return across.names.contains(FormulaWords.along) && up.names.contains(FormulaWords.along)
        case .formula, .arrow, .area, .bars, .text, .matrix, .span, .stamp: return false
        }
    }

    /// Whether it gets a marker color of its own. Points, lines and words are in the pen's ink unless a color is given.
    var takesTint: Bool {
        switch self {
        // `1 0..2` is a curve as well, but `1/n 1..9` is a row of dots.
        case let .formula(formula, span): return !formula.names.isDisjoint(with: FormulaWords.variables) || span != nil && formula.names.isDisjoint(with: StageNumber.counters)
        case let .pair(across, up, _): return !across.names.union(up.names).isDisjoint(with: FormulaWords.variables)
        case .equation, .arrow, .path, .polygon, .blob, .circle, .area, .bars, .span: return true
        case .line, .angle, .text, .matrix, .stamp: return false
        }
    }
}
