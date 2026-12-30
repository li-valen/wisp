import LiveWatchCore

/// The best move and why, with nothing touched: for somebody who asks what to do, or why something was bad.
extension BoardPlay {
    private static let lookTime = 0.8, mostMoves = 6

    func advice() throws -> String {
        if try rules.won(state) { return "It is over: \(state.text)." }
        let asked = try order.move.map(verdict)
        let best = try source.answer(state, within: Self.lookTime, lines: 3).map(engineWords) ?? solverWords()
        return ([best] + [asked].compactMap { $0 }).joined(separator: " ")
    }

    private func engineWords(_ answer: EngineAnswer) throws -> String {
        guard try rules.after(state, BoardMove(text: answer.best)) != nil else { throw SolverTrouble.breaksRules(move: answer.best, number: 1, from: state.text) }
        let line = answer.lines.first { $0.moves.first == answer.best }, others = answer.lines.filter { $0.moves.first != answer.best }
        let best = "Best is \(try places(BoardMove(text: answer.best)))" + (line.map { ", \(Self.score($0)), then \($0.moves.dropFirst().prefix(Self.mostMoves).joined(separator: " "))" } ?? "")
        let next = others.isEmpty ? "" : " After it: " + others.map { "\($0.moves[0]) \(Self.score($0))" }.joined(separator: ", ") + "."
        return best + "." + next + " Scores are in pawns, for whoever moves now."
    }

    private static func score(_ line: EngineAnswer.Line) -> String {
        if let mate = line.mate { return mate > 0 ? "mate in \(mate)" : "mated in \(-mate)" }
        return line.score.map { "\($0 < 0 ? "-" : "+")\(abs($0) / 100).\(abs($0) % 100 / 10)" } ?? "no score"
    }

    private func solverWords() throws -> String {
        let steps = try rules.hasOther ? next(source.moves(for: state, within: SolverCheck.moveTime)) : SolverCheck(rules: rules).plan(from: state)
        guard let first = steps.first else { throw SolverTrouble.noMove(state.text) }
        let more = steps.dropFirst().prefix(Self.mostMoves).map(\.move.text)
        let whole = try steps.last.map { try rules.won($0.next) } ?? false
        return "Best is \(try places(first.move))" + (more.isEmpty ? "" : ", then \(more.joined(separator: " and "))") + (whole ? ", \(steps.count) moves in all to the end." : ".")
    }

    private func next(_ moves: [BoardMove]) throws -> [SolverCheck.Step] {
        guard let move = moves.first else { return [] }
        guard let next = try rules.after(state, move) else { throw SolverTrouble.breaksRules(move: move.text, number: 1, from: state.text) }
        return [SolverCheck.Step(move: move, next: next)]
    }

    /// The move, and where its cells are.
    private func places(_ move: BoardMove) throws -> String {
        let cells = try rules.gestures(move).flatMap { gesture -> [BoardCell] in
            switch gesture {
            case let .click(cell): [cell]
            case let .carry(from, to): [from, to]
            case .key, .type, .point, .pick: []
            }
        }.filter(reader.grid.contains)
        let pixels = cells.map { reader.grid.box($0) }.map { "\($0.midX),\($0.midY)" }
        return move.text + (pixels.isEmpty ? "" : " (pixel \(pixels.joined(separator: " to ")))")
    }

    /// What there is to say about the move that they ask about.
    private func verdict(_ move: BoardMove) throws -> String {
        guard let next = try rules.after(state, move) else { return "\(move.text) is against the rules here." }
        if let line = try source.answer(state, within: Self.lookTime, only: move.text)?.lines.first {
            return "\(move.text) has \(Self.score(line)): it goes on with \(line.moves.dropFirst().prefix(Self.mostMoves).joined(separator: " "))."
        }
        guard !rules.hasOther, next.isKnown else { return "" }
        do { return "After \(move.text) it takes \(try SolverCheck(rules: rules).plan(from: next).count) more moves." } catch SolverTrouble.noMove, SolverTrouble.notSolved {
            return "After \(move.text) it can't be solved any more."
        }
    }
}
