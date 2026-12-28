/// How fast a play goes.
public enum Speed: Double, CaseIterable, Sendable {
    case usual = 1, slow = 0.5, fast = 2

    /// Slower comes first, because that is what somebody wants who did not follow.
    var next: Speed {
        switch self {
        case .usual: return .slow
        case .slow: return .fast
        case .fast: return .usual
        }
    }

    /// By one step, and never beyond the last.
    func step(slower: Bool) -> Speed {
        switch self {
        case .usual: return slower ? .slow : .fast
        case .slow: return slower ? .slow : .usual
        case .fast: return slower ? .usual : .fast
        }
    }

    var title: String {
        switch self {
        case .usual: return "1×"
        case .slow: return "½×"
        case .fast: return "2×"
        }
    }

    var spoken: String {
        switch self {
        case .usual: return "normal speed"
        case .slow: return "half speed"
        case .fast: return "double speed"
        }
    }
}

/// The time of a play, which can go slower or faster than the one on the wall. Changing the speed never makes it jump.
struct PaceClock: Equatable, Sendable {
    let speed: Speed
    private let wall: Double
    private let time: Double

    init() { self.init(speed: .usual, wall: 0, time: 0) }

    private init(speed: Speed, wall: Double, time: Double) { (self.speed, self.wall, self.time) = (speed, wall, time) }

    func time(at wall: Double) -> Double { time + (wall - self.wall) * speed.rawValue }

    func going(_ speed: Speed, from wall: Double) -> PaceClock { PaceClock(speed: speed, wall: wall, time: time(at: wall)) }
}
