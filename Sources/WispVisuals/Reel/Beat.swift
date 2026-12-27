import Foundation

/// A step with its time in the play, and with everything about it that can be known before it runs.
public struct Beat: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case trace, show, run(from: Double), apply
        case move(Move)
        case morph(from: String, Outline.Match)
    }

    /// A movement of a whole shape. At part 0 it is where it starts, and at part 1 where the picture has it.
    enum Move: Equatable, Sendable {
        case shift(Spot)
        case turn(Double, about: Spot)
        case flip(Spot, along: Spot)

        func placement(_ part: Double) -> Placement {
            if part >= 1 { return .still }
            switch self {
            case let .shift(way): return Placement(shift: way * (1 - part))
            case let .turn(angle, center): return Placement(.turn(-angle * (1 - part)), around: center)
            case let .flip(spot, along):
                // Across the line, everything shrinks to nothing and grows again on the other side.
                let across = Spot(-along.y, along.x), size = -cos(.pi * part)
                return Placement(LinearMap(
                    along.x * along.x + size * across.x * across.x, along.x * along.y + size * across.x * across.y,
                    along.x * along.y + size * across.x * across.y, along.y * along.y + size * across.y * across.y
                ), around: spot)
            }
        }
    }

    public let step: Step
    /// Its number among the steps of the stage, from 0.
    public let index: Int
    /// In seconds of the reel.
    public let start: Double
    public let seconds: Double
    let targets: Set<String>
    let action: Action

    public var end: Double { start + seconds }

    /// How much of it is done, from 0 to 1, gently at both ends.
    func part(at time: Double) -> Double {
        let part = max(0, min(1, (time - start) / max(seconds, 0.001)))
        return part * part * (3 - 2 * part)
    }
}

/// The times of the steps, one after the other. All of them together take no longer than `StageLimits.seconds`.
struct BeatTimes {
    /// A breath between two steps.
    private static let rest = 0.15

    let spans: [(start: Double, seconds: Double)]

    init(_ steps: [Step]) {
        let spans = steps.reduce(into: [(start: Double, seconds: Double)]()) { spans, step in
            let end = spans.map { $0.start + $0.seconds }.max()
            let start = step.isTogether ? spans.last?.start ?? 0 : end.map { $0 + Self.rest } ?? 0
            spans.append((start, step.seconds))
        }
        let length = spans.map { $0.start + $0.seconds }.max() ?? 0
        let scale = length > StageLimits.seconds ? StageLimits.seconds / length : 1
        self.spans = spans.map { ($0.start * scale, $0.seconds * scale) }
    }
}
