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
