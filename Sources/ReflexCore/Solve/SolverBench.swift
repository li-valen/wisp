import Foundation

/// The solvers of this launch by their names, each tried out as soon as it is there, beside whatever else goes on.
final class SolverBench: @unchecked Sendable {  // everything mutable is guarded by `lock`
    private enum Trial { case passed(SolverWorld), failed(SolverTrouble) }

    private let lock = NSCondition()
    private var trials: [String: (order: SolverText, trial: Trial?)] = [:]
    private let shelf: any SolverKeeping

    init(_ shelf: any SolverKeeping) { self.shelf = shelf }

    /// Returns at once.
    func tryOut(_ order: SolverText, examples: [String] = []) {
        lock.withLock { trials[order.name] = (order, nil) }
        let thread = Thread { [self] in
            let trial: Trial
            do {
                let world = try SolverWorld(order)
                try SolverCheck(rules: SolverRules(world)).passesTests(examples)
                trial = .passed(world)
            } catch { trial = .failed(error as? SolverTrouble ?? .broken("Error", in: "the solver")) }
            lock.withLock {
                // A newer one of the same name may have come.
                if trials[order.name]?.order == order { trials[order.name] = (order, trial) }
                lock.broadcast()
            }
        }
        (thread.stackSize, thread.qualityOfService, thread.name) = (8 << 20, .userInitiated, "wisp.solver")
        thread.start()
    }

    /// The one with that name, once it has passed. If there is none it takes the one from the last time, which has to pass again.
    func solver(_ name: String, isOver: () -> Bool) throws -> SolverWorld {
        if lock.withLock({ trials[name] == nil }) {
            guard let kept = shelf.solver(name) else { throw SolverTrouble.none(name) }
            tryOut(SolverText(name: name, code: kept.code), examples: kept.examples)
        }
        return try lock.withLock {
            while true {
                switch trials[name]?.trial {
                case let .passed(world): return world
                case let .failed(trouble):
                    // Written anew it is another one, and the shelf must not bring it back.
                    trials[name] = nil
                    if !trouble.isPassing { shelf.drop(name) }
                    throw trouble
                case nil: _ = lock.wait(until: Date(timeIntervalSinceNow: 0.02))
                }
                if isOver() { throw SolverTrouble.stopped }
            }
        }
    }

    /// It was wrong with a board that it has not seen before.
    func hasFailed(_ name: String) {
        lock.withLock { trials[name] = nil }
        shelf.drop(name)
    }

    /// It has worked.
    func keep(_ world: SolverWorld, example: BoardState) {
        shelf.keep(KeptSolver(
            name: world.order.name, code: world.order.code, examples: [example.json], letters: example.names.sorted(), facts: example.facts.keys.sorted(),
            engine: world.engine, needsEngine: !world.functions.contains(.solve)
        ))
    }
}
