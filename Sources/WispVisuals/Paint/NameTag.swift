import CoreGraphics
import Foundation
import WispCanvas

/// A name or a number on a stage, and what it stands next to.
///
/// What a matrix has carried has two places. Its own name stays where it was, since `v` is what the matrix was applied to, and what became of it is
/// called `Tv`.
struct NameTag: Sendable {
    enum Host: Equatable, Sendable {
        /// Wherever the thing is.
        case thing
        /// Where a matrix found it.
        case start
        /// Where the matrices have taken it. The name comes once they are there.
        case image
    }

    /// The first name of a thing has the id of the thing.
    let id: String
    let figure: String
    let host: Host
    let kind: NamePlan.Kind
    let label: String
    /// Nil for a number.
    let words: InkWords?
    /// "area 5" on a shape that has this area. The number follows the shape.
    var area: AreaName?
    /// It says something about the finished picture, so it would be wrong on the way there.
    var isResult = false

    /// The thing as its painter has to see it to say where this name may stand.
    func shape(of figure: Figure) -> Figure? {
        switch host {
        case .thing: return figure.named(label, form: figure.form, before: figure.before)
        case .start: return figure.before.map { figure.named(label, form: $0, before: nil) }
        case .image: return figure.named(label, form: figure.form, before: nil)
        }
    }

    /// How much of it is there, from 0 to 1. `arrived` is that for the end of the play.
    func presence(_ figure: Figure, arrived: Double) -> Double {
        // A name comes with the end of its line, not before there is anything to name.
        let drawn = figure.presence * max(0, min(1, figure.reach * 4 - 3))
        let settled = isResult ? min(arrived, max(0, min(1, figure.arrival * 6 - 5))) : 1
        return drawn * (host == .image ? max(0, min(1, figure.arrival * 6 - 5)) : settled)
    }

    /// What it says at a moment.
    func words(_ figure: Figure, isDone: Bool) -> InkWords? {
        guard let area, !isDone, let size = StageForm.area(of: figure.form) else { return words }
        return InkWords(area.text(size), .label, width: StageLabel.width)
    }
}

/// "area 5", read as a word and a number.
struct AreaName: Sendable {
    let word: String
    let value: Double

    init?(_ label: String) {
        let parts = label.replacingOccurrences(of: "=", with: " ").split(separator: " ")
        guard parts.count == 2, parts[0].lowercased() == "area", let value = (try? Formula(String(parts[1])))?.constant else { return nil }
        (word, self.value) = (String(parts[0]) + (label.contains("=") ? " =" : ""), value)
    }

    /// With one decimal on the way, or two for a small one. More would only flicker.
    func text(_ size: Double) -> String { word + " " + StageNumber.text(size, decimals: size.isLess(than: 0.95) ? 2 : 1) }

    func isRight(for size: Double) -> Bool { abs(size - value) <= 0.02 * max(abs(value), abs(size)) }
}

// MARK: - Which names a figure has

extension NameTag {
    /// `figures` are all of the finished picture, and `maps` the names of the matrices that carry this one, the first one first.
    /// - Parameter isChanging: Whether its shape is another one on the way.
    static func tags(for figure: Figure, among figures: [Figure], maps: [String?], isChanging: Bool, in room: StageRoom) -> [NameTag] {
        guard figure.nameKind != .number else {
            return figure.label.isEmpty ? [] : [NameTag(id: figure.id, figure: figure.id, host: .thing, kind: .number, label: figure.label, words: nil)]
        }
        func tag(_ host: Host, _ label: String, id: String? = nil, area: AreaName? = nil, isResult: Bool = false) -> NameTag {
            NameTag(
                id: id ?? figure.id, figure: figure.id, host: host, kind: figure.nameKind, label: label,
                words: StageLabel.words(label, on: figure.form, in: room.kind), area: area, isResult: isResult
            )
        }
        let image = "@image " + figure.id
        guard let before = figure.before else {
            guard !figure.label.isEmpty else { return [] }
            let area = AreaName(figure.label).flatMap { $0.isRight(for: StageForm.area(of: figure.form) ?? .nan) ? $0 : nil }
            return [tag(.thing, figure.label, area: area, isResult: isChanging && area == nil && isAboutResult(figure, []))]
        }
        if case let (.span(start), .span(end)) = (before, figure.form) {
            let name = figure.label.isEmpty ? [] : [tag(start.isAlong(end) || end.length < 1e-9 ? .thing : .start, figure.label)]
            // The line stays, and the vectors on it get so many times as long.
            return name + (start.isAlong(end) && maps.count == 1 ? [tag(.image, factor(from: start, to: end), id: image)] : [])
        }
        guard !figure.label.isEmpty else { return [] }
        if let area = AreaName(figure.label), let (old, new) = areas(before, figure.form) {
            if area.isRight(for: new) { return [tag(.thing, figure.label, area: area)] }
            if area.isRight(for: old) { return [tag(.start, figure.label), tag(.image, area.word + " " + StageNumber.text(new, decimals: StageNumber.decimals(for: new)), id: image)] }
        }
        if isAboutResult(figure, maps) { return [tag(.thing, figure.label, isResult: true)] }
        let isTaken = figures.contains { $0.id != figure.id && $0.isNamed(at: figure, in: room) }
        return [tag(.start, figure.label)] + (isTaken ? [] : name(of: figure, after: maps).map { [tag(.image, $0, id: image)] } ?? [])
    }

    /// Whether a name can only be meant for what the matrices have made: `Tv` on the vector v itself, `det T` in the square, or words with a number on a shape.
    private static func isAboutResult(_ figure: Figure, _ maps: [String?]) -> Bool {
        guard let own = StageLabel.math(figure.label) else { return figure.form.isClosed && figure.label.contains(where: \.isNumber) }
        let isMapped = maps.compactMap { $0 }.contains { own.hasPrefix($0) && own.count > $0.count && !own.dropFirst($0.count).allSatisfy { "'_{}0123456789".contains($0) } }
        return isMapped || own.contains("\\det")
    }

    /// `T v`, or the coordinates when one of them has no name that math can be made of. Nil for what has no single place.
    private static func name(of figure: Figure, after maps: [String?]) -> String? {
        let letters = maps.compactMap { $0 }
        let place = figure.form.place
        // Of `w = u+2v` the name is w.
        if letters.count == maps.count, let own = StageLabel.math(figure.label)?.split(separator: "=").first.map({ $0.trimmingCharacters(in: .whitespaces) }), figure.form.isClosed || figure.isArrowOrDot {
            let isSum = own.contains { "+-=<>".contains($0) }
            return "$" + letters.reversed().joined(separator: "\\,") + (isSum ? "(\(own))" : "\\," + own) + "$"
        }
        guard figure.isArrowOrDot, let place else { return nil }
        func text(_ value: Double) -> String { StageNumber.text(value, decimals: StageNumber.decimals(for: value)) }
        return "(\(text(place.x)), \(text(place.y)))"
    }

    private static func factor(from start: Spot, to end: Spot) -> String {
        let value = (start * end).sum() / (start * start).sum()
        return "\u{00D7}" + StageNumber.text(value, decimals: StageNumber.decimals(for: value))
    }

    private static func areas(_ before: StageForm, _ after: StageForm) -> (Double, Double)? {
        StageForm.area(of: before).flatMap { old in StageForm.area(of: after).map { (old, $0) } }
    }
}

private extension Spot {
    func isAlong(_ other: Spot) -> Bool { length > 1e-9 && other.length > 1e-9 && abs(x * other.y - y * other.x) <= 1e-6 * length * other.length }
}

public extension Figure {
    /// Whether a matrix has made an arrow longer and left it on its line.
    var hasGrown: Bool {
        guard case let .arrow(start, old)? = before, case let .arrow(from, new) = form, start == from else { return false }
        let (first, last) = (old - start, new - start)
        return first.isAlong(last) && (first * last).sum() > 0 && last.length > first.length * 1.02
    }
}

extension Figure {
    var isArrowOrDot: Bool {
        switch form {
        case .arrow, .dot: return true
        default: return false
        }
    }

    /// Whether this one already says what the image of another one is, as `arrow T(u) "Tu"` does.
    fileprivate func isNamed(at other: Figure, in room: StageRoom) -> Bool {
        guard isArrowOrDot, other.isArrowOrDot, !label.isEmpty, before == nil, let own = form.place, let place = other.form.place else { return false }
        return room.point(own).gap(to: room.point(place)) < 4
    }

    func named(_ label: String, form: StageForm, before: StageForm?) -> Figure {
        Figure(
            id: id, form: form, before: before, label: label, tint: tint, isDashed: isDashed, isFaint: isFaint, isBelow: isBelow, reach: reach, presence: presence,
            arrival: arrival, decimals: decimals
        )
    }

    var nameKind: NamePlan.Kind {
        switch form {
        case .text: return .fixed
        case .number: return .number
        case .stamp: return .stamp
        // An angle is named in its opening, where nothing else may stand.
        case .polygon, .blob, .area, .outline(_, true), .angle: return .inside
        default: return .beside
        }
    }
}

extension StageForm {
    var isClosed: Bool {
        switch self {
        case .polygon, .blob, .oval, .outline(_, true): return true
        default: return false
        }
    }

    /// Of a closed shape, or nil.
    static func area(of form: StageForm) -> Double? {
        switch form {
        case let .oval(_, first, second): return .pi * abs(first.x * second.y - first.y * second.x)
        case let .polygon(spots), let .outline(spots, true): return area(of: spots)
        case let .blob(spots): return area(of: Outline.smooth(spots, isClosed: true))
        default: return nil
        }
    }

    private static func area(of ring: [Spot]) -> Double {
        abs(zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.0.y * $1.1.x }) / 2
    }
}
