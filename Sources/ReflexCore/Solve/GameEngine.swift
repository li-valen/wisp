/// Something that gives moves for a board: a solver of Claude's, or a program that somebody else has written and the person has installed.
protocol MoveGiving {
    /// The best moves first. For a puzzle, all of them in their order.
    func moves(for state: BoardState, within seconds: Double) throws -> [BoardMove]
}

/// What an engine says to one position.
public struct EngineAnswer: Equatable, Sendable {
    /// One way that the game can go on, the best one first.
    public struct Line: Equatable, Sendable {
        public let moves: [String]
        /// In hundredths of a pawn, for whoever moves.
        public let score: Int?
        /// So many moves to the end, minus if it is the own one.
        public let mate: Int?
        public init(moves: [String], score: Int? = nil, mate: Int? = nil) { (self.moves, self.score, self.mate) = (moves, score, mate) }
    }

    public let best: String
    public let lines: [Line]
    public init(best: String, lines: [Line]) { (self.best, self.lines) = (best, lines) }
}

public struct EngineQuestion: Equatable, Sendable {
    /// As the engine wants it, for chess a FEN.
    public let position: String
    public let seconds: Double
    public var level: Int?
    /// How many ways to go on, and only with this move first.
    public var lines = 1, only: String?
    public init(position: String, seconds: Double, level: Int? = nil, lines: Int = 1, only: String? = nil) {
        (self.position, self.seconds, self.level, self.lines, self.only) = (position, seconds, level, lines, only)
    }
}

/// A running engine. The real one is a process of its own, in ReflexMac.
public protocol GameEngine: Sendable {
    /// Nil if it does not answer, has ended, or says something that makes no sense.
    func answer(_ question: EngineQuestion, unless isOver: @escaping () -> Bool) -> EngineAnswer?
    /// Returns once it is gone for certain.
    func end()
}

public protocol EngineOpening: Sendable {
    /// Starts it. Nil if it is not on this Mac.
    func open(_ name: String) -> (any GameEngine)?
    /// Asks the person, once, whether to get it. Returns at once.
    func offer(_ name: String)
}

public struct NoEngines: EngineOpening {
    public init() {}
    public func open(_ name: String) -> (any GameEngine)? { nil }
    public func offer(_ name: String) {}
}

/// Asks the engine, and the solver that Claude wrote as long as there is none, or once it is gone.
final class MoveSource: MoveGiving {
    private let rules: SolverRules, engines: any EngineOpening, level: Int?
    private var engine: (any GameEngine)?
    private var hasOffered = false
    /// How long to wait until it is looked for again: the person may be getting it right now.
    private var skipped = 0

    init(_ rules: SolverRules, _ engines: any EngineOpening, level: Int?) { (self.rules, self.engines, self.level) = (rules, engines, level) }

    deinit { engine?.end() }
    func end() {
        engine?.end()
        engine = nil
    }

    func moves(for state: BoardState, within seconds: Double) throws -> [BoardMove] {
        if let name = rules.world.engine {
            // What it says has to be a move by the rules that Claude wrote. If not, that is no engine to go by.
            for _ in 0..<2 {
                guard let engine = running(name) else { break }
                if let answer = engine.answer(EngineQuestion(position: try rules.position(state), seconds: seconds, level: level), unless: rules.isOver),
                   case let move = BoardMove(text: answer.best), try rules.after(state, move) != nil { return [move] }
                if rules.isOver() { throw SolverTrouble.stopped }
                end()
            }
            guard rules.world.functions.contains(.solve) else { throw SolverTrouble.noEngine(name, from: state.text) }
        }
        return try rules.solve(state, within: SolverCheck.moveTime)
    }

    /// The best ways to go on, for whoever wants to know why.
    func answer(_ state: BoardState, within seconds: Double, lines: Int = 1, only: String? = nil) throws -> EngineAnswer? {
        guard let name = rules.world.engine, let engine = running(name) else { return nil }
        return engine.answer(EngineQuestion(position: try rules.position(state), seconds: seconds, lines: lines, only: only), unless: rules.isOver)
    }

    private func running(_ name: String) -> (any GameEngine)? {
        if let engine { return engine }
        if hasOffered, skipped < 4 { skipped += 1; return nil }
        (engine, skipped) = (engines.open(name), 0)
        if engine == nil, !hasOffered {
            hasOffered = true
            engines.offer(name)
        }
        return engine
    }
}
