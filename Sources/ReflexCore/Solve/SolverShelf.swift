import Foundation
import os
import WispHandsCore

/// A solver that has worked, for the next time. Nothing in it says where that was.
public struct KeptSolver: Codable, Equatable, Sendable {
    public let name: String
    public let code: String
    /// Boards that it has solved. It has to solve them again before it is used.
    public let examples: [String]
    public let letters: [String], facts: [String]
    public let engine: String?, needsEngine: Bool
    public var lastUsed = Date(timeIntervalSince1970: 0)

    public init(name: String, code: String, examples: [String], letters: [String], facts: [String], engine: String?, needsEngine: Bool) {
        (self.name, self.code, self.examples, self.letters, self.facts, self.engine, self.needsEngine) = (name, code, examples, letters, facts, engine, needsEngine)
    }

    fileprivate func used(at moment: Date, adding others: [String]) -> KeptSolver {
        let examples = (self.examples + others.filter { !self.examples.contains($0) }).filter { $0.utf8.count <= 4_000 }.prefix(3)
        var next = KeptSolver(name: name, code: code, examples: Array(examples), letters: letters, facts: facts, engine: engine, needsEngine: needsEngine)
        next.lastUsed = moment
        return next
    }

    /// The file can have been changed by anybody who uses this Mac.
    fileprivate var isSound: Bool { SolverOrder(name: name, code: code)?.name == name && examples.count <= 3 && letters.count <= 60 && facts.count <= 20 }
}

public protocol SolverKeeping: Sendable {
    func solver(_ name: String) -> KeptSolver?
    func keep(_ solver: KeptSolver)
    func drop(_ name: String)
}

public struct NoShelf: SolverKeeping {
    public init() {}
    public func solver(_ name: String) -> KeptSolver? { nil }
    public func keep(_ solver: KeptSolver) {}
    public func drop(_ name: String) {}
}

/// The solvers in one file on this Mac. Never sent anywhere but by their names, to Claude, when somebody wants to play again.
public final class SolverShelf: SolverKeeping, @unchecked Sendable {  // `held` is guarded by `lock`
    public static let standardFile = URL.applicationSupportDirectory.appending(path: "Wisp/solvers.json", directoryHint: .notDirectory)
    static let most = 30, mostBytes = 600_000
    private static let log = Logger(subsystem: "com.valen.wisp", category: "solver")

    private let file: URL, now: @Sendable () -> Date
    private let lock = NSLock()
    private var held: [KeptSolver]?

    public init(file: URL, now: @escaping @Sendable () -> Date = { Date() }) { (self.file, self.now) = (file, now) }

    /// The one that was used last comes first.
    public var all: [KeptSolver] { lock.withLock { read() } }

    public func solver(_ name: String) -> KeptSolver? { all.first { $0.name == name } }

    public func keep(_ solver: KeptSolver) {
        lock.withLock {
            let others = read().filter { $0.name != solver.name }, before = read().first { $0.name == solver.name && $0.code == solver.code }
            write([solver.used(at: now(), adding: before?.examples ?? [])] + others.prefix(Self.most - 1))
        }
    }

    public func drop(_ name: String) { lock.withLock { if read().contains(where: { $0.name == name }) { write(read().filter { $0.name != name }) } } }

    /// What Claude hears of it.
    public func help(engines: [String]) -> SolvingHelp {
        let ready = all.filter { !$0.needsEngine || engines.contains($0.engine ?? "") }
        return SolvingHelp(kept: ready.prefix(12).map { SolvingHelp.Kept(name: $0.name, letters: $0.letters, facts: $0.facts) }, engines: engines)
    }

    private func read() -> [KeptSolver] {
        if let held { return held }
        guard let data = try? Data(contentsOf: file) else { return [] }  // there is none before the first game
        guard data.count <= Self.mostBytes, let all = try? JSONDecoder().decode([KeptSolver].self, from: data) else {
            Self.log.error("The kept solvers cannot be read")
            return []
        }
        held = all.filter(\.isSound)
        return held ?? []
    }

    private func write(_ all: [KeptSolver]) {
        var (all, data) = (all, (try? JSONEncoder().encode(all)) ?? Data())
        while data.count > Self.mostBytes, !all.isEmpty { (all, data) = (all.dropLast(), (try? JSONEncoder().encode(Array(all.dropLast()))) ?? Data()) }
        held = all
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch { Self.log.error("The solvers were not kept: \((error as NSError).code)") }
    }
}
