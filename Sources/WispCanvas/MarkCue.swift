import Foundation

/// A stretch of time, such as one stroke of the pen.
public struct InkSpan: Equatable, Sendable {
    public let start: Date
    public let length: TimeInterval
    public var end: Date { start.addingTimeInterval(length) }

    public init(start: Date, length: TimeInterval) {
        (self.start, self.length) = (start, max(length, 0.001))
    }

    /// From 0 to 1.
    public func progress(at now: Date) -> Double { max(0, min(1, now.timeIntervalSince(start) / length)) }

    /// The same, but over by `end`. What has begun goes on from where it is and only gets faster.
    public func done(by end: Date, at now: Date) -> InkSpan {
        guard self.end > end, end > now else { return self }
        guard now > start else { return InkSpan(start: min(start, now), length: end.timeIntervalSince(min(start, now))) }
        let part = progress(at: now), rest = end.timeIntervalSince(now) / (1 - part)
        return InkSpan(start: now.addingTimeInterval(-part * rest), length: rest)
    }
}

/// When a mark is drawn, and what of it can be seen.
public struct MarkCue: Equatable, Sendable {
    /// Marks that belong to the same words have the same number.
    public let sentence: Int
    /// Nil while its words have not been said.
    public var pen: InkSpan?
    /// It has made room for the next one.
    public var isGone = false
    public var hasLabel = true
    /// It never makes room, and neither does its label, so all that come later keep off both.
    public let stays: Bool
    public var isSeen: Bool { pen != nil && !isGone }
    /// When its label comes. Nil while its words have not been said.
    public var labelStart: Date? { pen?.end.addingTimeInterval(MarkBrush.labelWait) }

    public init(sentence: Int, pen: InkSpan? = nil, stays: Bool = false) { (self.sentence, self.pen, self.stays) = (sentence, pen, stays) }

    /// The same mark with other words, or drawn with them.
    public func told(with sentence: Int, pen: InkSpan? = nil) -> MarkCue { MarkCue(sentence: sentence, pen: pen, stays: stays) }
}

public extension DrawCommand {
    /// Lines, arrows and numbers build one picture together, so they stay when the next one comes. All others take turns.
    var buildsPicture: Bool {
        switch self {
        case .arrow, .pen, .step: return true
        default: return false
        }
    }

    /// Nil for a line on a board.
    internal var markLabel: String? {
        switch self {
        case let .point(_, label, _), let .circle(_, label, _), let .box(_, label, _), let .arrow(_, _, label, _), let .underline(_, _, label, _),
             let .step(_, _, label, _), let .pen(_, label, _), let .marker(_, label, _): return label
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
    }
}
