import Foundation

/// One moment of a math board, ready to paint.
struct MathBoardScene {
    let board: LaidOutMathBoard
    /// How far each new line has come in, from 0 to 1. Lines that are not listed are all the way in.
    let entering: [String: CGFloat]
    let title: CGFloat
    /// How coral each line is. Lines that are not listed are not.
    let emphasis: [String: CGFloat]
    /// How far the other lines have stepped back.
    let quiet: CGFloat
    let isReduced: Bool

    func progress(of id: String) -> CGFloat { entering[id] ?? 1 }

    /// All at rest, or a line on its way in.
    static func still(_ board: LaidOutMathBoard, entering: [String: CGFloat] = [:]) -> MathBoardScene {
        MathBoardScene(
            board: board, entering: entering, title: 1, emphasis: board.emphasis.map { [$0: 1] } ?? [:], quiet: board.isQuiet ? 1 : 0, isReduced: false
        )
    }
}

/// Carries a board from one layout to the next. Immutable: every change makes a new one, which starts from what is on the
/// screen at that moment. So a fast stream never waits for an animation, and nothing jumps.
struct MathBoardMotion {
    static let entrance: TimeInterval = 0.19
    static let move: TimeInterval = 0.24
    /// Between two lines that arrive together, and at most in all, so that everything is there within 280 ms.
    private static let stagger: TimeInterval = 0.035
    private static let longestStagger: TimeInterval = 0.08

    private let from: LaidOutMathBoard?
    private let to: LaidOutMathBoard
    private let births: [String: TimeInterval]
    private let titleBirth: TimeInterval
    private let changedAt: TimeInterval
    private let previous: (emphasis: [String: CGFloat], quiet: CGFloat)
    private let emphasizedAt: TimeInterval

    init(_ board: LaidOutMathBoard, at now: TimeInterval) {
        (from, to) = (nil, board)
        births = Self.births(of: board.rows.map(\.id), at: now)
        (titleBirth, changedAt, emphasizedAt) = (now, now, now)
        previous = ([:], 0)
    }

    private init(_ old: MathBoardMotion, to next: LaidOutMathBoard, at now: TimeInterval) {
        let isEmphasisNew = next.emphasis != old.to.emphasis || next.isQuiet != old.to.isQuiet
        let known = Set(old.to.rows.map(\.id))
        from = old.shown(at: now)
        to = next
        births = old.births.merging(Self.births(of: next.rows.map(\.id).filter { !known.contains($0) }, at: now)) { $1 }
        titleBirth = old.titleBirth
        changedAt = now
        previous = isEmphasisNew ? (old.emphasis(at: now), old.quiet(at: now)) : old.previous
        emphasizedAt = isEmphasisNew ? now : old.emphasizedAt
    }

    func advanced(to next: LaidOutMathBoard, at now: TimeInterval) -> MathBoardMotion {
        // Another board, or one that started over.
        guard next.board.title == to.board.title, next.rows.count >= to.rows.count else { return MathBoardMotion(next, at: now) }
        return MathBoardMotion(self, to: next, at: now)
    }

    /// When everything has come to rest.
    var end: TimeInterval { max(changedAt + Self.move, emphasizedAt + Self.move, (births.values.max() ?? changedAt) + Self.entrance) }

    func scene(at now: TimeInterval, isReduced: Bool) -> MathBoardScene {
        MathBoardScene(
            board: isReduced ? to : shown(at: now),
            entering: births.mapValues { MathEase.clamp(CGFloat((now - $0) / Self.entrance)) }.filter { $0.value < 1 },
            title: MathEase.clamp(CGFloat((now - titleBirth) / Self.entrance)), emphasis: emphasis(at: now), quiet: quiet(at: now), isReduced: isReduced
        )
    }

    private static func births(of ids: [String], at now: TimeInterval) -> [String: TimeInterval] {
        let step = min(stagger, longestStagger / Double(max(ids.count - 1, 1)))
        return Dictionary(zip(ids, ids.indices.map { now + Double($0) * step }), uniquingKeysWith: { first, _ in first })
    }

    private func shown(at now: TimeInterval) -> LaidOutMathBoard {
        let part = MathEase.inOut(CGFloat((now - changedAt) / Self.move))
        guard let from, part < 1 else { return to }
        return to.blended(from: from, part)
    }

    private func emphasis(at now: TimeInterval) -> [String: CGFloat] {
        let part = MathEase.out(CGFloat((now - emphasizedAt) / Self.move))
        var strengths = previous.emphasis.mapValues { $0 * (1 - part) }
        if let id = to.emphasis { strengths[id] = max(part, (previous.emphasis[id] ?? 0)) }
        return strengths.filter { $0.value > 0 }
    }

    private func quiet(at now: TimeInterval) -> CGFloat {
        let part = MathEase.out(CGFloat((now - emphasizedAt) / Self.move))
        return previous.quiet + ((to.isQuiet ? 1 : 0) - previous.quiet) * part
    }
}

/// Curves of motion. All take any number and clamp it to 0 ... 1.
enum MathEase {
    static func clamp(_ t: CGFloat) -> CGFloat { max(0, min(1, t)) }

    /// Fast away, long settle.
    static func out(_ t: CGFloat) -> CGFloat { 1 - pow(1 - clamp(t), 4) }

    static func inOut(_ t: CGFloat) -> CGFloat {
        let t = clamp(t)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}
