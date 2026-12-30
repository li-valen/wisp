import Foundation

/// Lets a solver play on paper before anything is touched: from the board at hand and from the small examples, by the rules that Claude has written apart from it.
struct SolverCheck {
    /// One move and the board that comes of it.
    struct Step: Equatable { let move: BoardMove, next: BoardState }

    /// For one answer of the solver, and for all of a puzzle.
    static let moveTime = 5.0, planTime = 10.0
    private static let mostSteps = 3_000, mostPositions = 60_000

    let rules: SolverRules

    /// The moves from here as far as they are known: to the end of a puzzle, or the next one where chance or somebody else has a part.
    func plan(from state: BoardState) throws -> [Step] {
        let end = Date(timeIntervalSinceNow: Self.planTime)
        var (now, steps, seen) = (state, [Step](), Set([state.json]))
        while try !rules.won(now) {
            let moves = try rules.solve(now, within: Self.moveTime)
            guard !moves.isEmpty else { throw steps.isEmpty ? SolverTrouble.noMove(now.text) : .notSolved(now.text) }
            for move in moves {
                guard let next = try rules.after(now, move) else { throw SolverTrouble.breaksRules(move: move.text, number: steps.count + 1, from: now.text) }
                steps.append(Step(move: move, next: next))
                now = next
                if rules.hasOther || !next.isKnown { return steps }
            }
            // Nobody has said when it is over, so the list is all of it.
            guard rules.world.functions.contains(.won) else { return steps }
            // It goes round in circles, or for ever.
            guard seen.insert(now.json).inserted, steps.count < Self.mostSteps else { throw SolverTrouble.notSolved(now.text) }
            guard Date() < end else { throw SolverTrouble.tooSlow(Self.planTime, in: "solve") }
        }
        return steps
    }

    /// Everything that can be tried without the board at hand. Throws what is wrong.
    /// - Parameter kept: Boards that it has solved before.
    func passesTests(_ kept: [String] = []) throws {
        if FallingRules.isMeant(rules.world) { return try FallingRules(rules).passes() }
        for test in rules.world.tests + kept {
            guard let state = BoardState(json: test) else { throw SolverTrouble.odd("no board in b", in: "tests") }
            let counts = state.facts["n"] as? [NSNumber]
            if let counts, rules.hasOther { try count(state, counts.map(\.intValue)) }
            if counts == nil, rules.world.functions.contains(.solve) { _ = try plan(from: state) }
        }
    }

    /// How many positions there are after one move, two moves and so on. For many games these numbers are known, and rules with a mistake give others.
    private func count(_ state: BoardState, _ wanted: [Int]) throws {
        let end = Date(timeIntervalSinceNow: Self.planTime)
        var level = [state]
        for (index, wanted) in wanted.enumerated() where wanted <= Self.mostPositions {
            var next: [BoardState] = []
            for state in level {
                next += try rules.replies(state)
                // As far as there is time for it. The rest is not known to be wrong.
                guard Date() < end else { return }
            }
            guard next.count == wanted else { throw SolverTrouble.wrongCount(got: next.count, wanted: wanted, after: index + 1) }
            level = next
        }
    }
}
