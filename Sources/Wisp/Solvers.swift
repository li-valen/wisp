import Combine
import Foundation
import ReflexCore
import ReflexMac
import WispHandsCore

/// What Wisp has for games and puzzles on this Mac: the solvers that have worked, and the engines that are installed. HANDS.md, section 13.
@MainActor
final class Solvers: ObservableObject {
    /// The kept ones, for the panel. The one that was used last comes first.
    @Published private(set) var kept: [KeptSolver] = []
    private let shelf: SolverShelf?
    private let engines: @Sendable () -> [String]

    /// Without a shelf it keeps nothing and knows none, so that no test reads or writes the person's.
    init(shelf: SolverShelf? = nil, engines: @escaping @Sendable () -> [String] = { [] }) { (self.shelf, self.engines) = (shelf, engines) }

    /// What Claude hears of it. Nil if the person's words ask for nothing of the kind.
    func help(for words: String) -> SolvingHelp? {
        SolverWords.mayNeed(words) ? help() : nil
    }

    func help() -> SolvingHelp {
        let engines = engines()
        return shelf?.help(engines: engines) ?? SolvingHelp(engines: engines)
    }

    /// Call it when the list comes into sight.
    func look() { kept = shelf?.all ?? [] }

    func delete(_ solver: KeptSolver) {
        shelf?.drop(solver.name)
        look()
    }
}

/// Asks once whether to get an engine: what it is, from where, under which license and how large. It looks like every other question of Wisp's, and is only answered by a click.
@MainActor
final class EnginePanel {
    private let panel: RiskPanel, drawings: Drawings
    init(over drawings: Drawings) { (panel, self.drawings) = (RiskPanel(over: drawings), drawings) }

    static func words(for engine: EngineInfo) -> String {
        "Get \(engine.title), so that Wisp plays \(engine.plays) really well? It is free (\(engine.license)), from \(engine.source), \(engine.size). It loads in the background."
    }

    /// Not while Wisp plays: the mouse is lent to it then, and the way to this question would stop the game.
    func ask(_ engine: EngineInfo) async -> Bool {
        while drawings.isLending { do { try await Task.sleep(for: .milliseconds(300)) } catch { return false } }
        return await panel.ask(Self.words(for: engine))
    }
}
