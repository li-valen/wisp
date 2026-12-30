import Foundation
import JavaScriptCore

/// A solver of Claude's in a JavaScript world of its own: its functions and nothing else. No network, no files, no timers, and an end for whatever takes too long or
/// too much memory. Everything goes in and out as JSON.
final class SolverWorld: @unchecked Sendable {  // one thread at a time, under `lock`
    enum Function: String, CaseIterable { case after, won, solve, replies, act, fen }

    /// So much more than before may be in use while a solver runs.
    static let mostMemory: UInt64 = 400 << 20
    private static let longestAnswer = 2_000_000

    let order: SolverText
    private let lock = NSRecursiveLock()
    private let context: JSContext
    private(set) var functions: Set<Function> = []
    private(set) var tests: [String] = []
    /// The engine that it wants to be asked, by the name in `EngineCatalog`.
    private(set) var engine: String?

    init(_ order: SolverText) throws {
        guard let context = JSContext() else { throw SolverTrouble.broken("Error", in: "the solver") }
        (self.order, self.context) = (order, context)
        for name in ["eval", "Function", "console", "WebAssembly"] { context.globalObject.deleteProperty(name) }
        // An object literal, whatever stands around it.
        let code = order.code.trimmingCharacters(in: CharacterSet(charactersIn: "; \n"))
        _ = try run("const P = (\(code)\n); 0", within: 2, named: "the solver")
        let has = try run("JSON.stringify(\(Self.list(Function.allCases.map(\.rawValue))).filter(k => typeof P[k] == 'function'))", within: 1, named: "the solver")
        functions = Set((Self.array(has) as? [String] ?? []).compactMap(Function.init))
        guard functions.contains(.after) else { throw SolverTrouble.missing("after") }
        let tests = try run("JSON.stringify((Array.isArray(P.tests) ? P.tests : []).slice(0, 24).map(t => JSON.stringify(t)))", within: 1, named: "tests")
        self.tests = Self.array(tests) as? [String] ?? []
        engine = try? run("typeof P.engine == 'string' ? P.engine : ''", within: 1, named: "engine").lowercased()
        if engine?.isEmpty ?? true || !functions.contains(.fen) { engine = nil }
        guard functions.contains(.solve) || engine != nil else { throw SolverTrouble.missing("solve") }
    }

    /// - Parameters:
    ///   - arguments: JSON each.
    ///   - isOver: Asked every 20 ms. The person may have stopped all of it.
    /// - Returns: JSON, or nil for null and undefined.
    func call(_ function: Function, _ arguments: [String], within seconds: Double, isOver: @escaping () -> Bool = { false }) throws -> String? {
        guard functions.contains(function) else { throw SolverTrouble.missing(function.rawValue) }
        let list = arguments.map { "JSON.parse(\(Self.quoted($0)))" }.joined(separator: ",")
        let answer = try run("(v => v == null ? '' : JSON.stringify(v))(P.\(function.rawValue)(\(list)))", within: seconds, named: function.rawValue, isOver: isOver)
        guard answer.utf8.count <= Self.longestAnswer else { throw SolverTrouble.tooMuch(in: function.rawValue) }
        return answer.isEmpty || answer == "undefined" ? nil : answer
    }

    private func run(_ script: String, within seconds: Double, named name: String, isOver: @escaping () -> Bool = { false }) throws -> String {
        try lock.withLock {
            let end = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1e9), before = Self.memory()
            var why: SolverTrouble?
            let limit = ScriptLimit.watch(context) {
                if isOver() { why = .stopped } else if DispatchTime.now().uptimeNanoseconds > end { why = .tooSlow(seconds, in: name) } else if Self.memory() > before + Self.mostMemory { why = .tooMuch(in: name) }
                return why != nil
            }
            // Without a limit nothing of it runs.
            guard let limit else { throw SolverTrouble.broken("Error", in: name) }
            context.exception = nil
            let value = withExtendedLifetime(limit) { context.evaluateScript(script) }
            if let why { throw why }
            if let mistake = context.exception {
                context.exception = nil
                let kind = mistake.forProperty("name")?.toString() ?? "Error", message = mistake.forProperty("message")?.toString() ?? ""
                throw SolverTrouble.broken(Self.plain(kind + (message.isEmpty ? "" : ": " + message)), in: name)
            }
            return value?.toString() ?? ""
        }
    }

    /// What JavaScriptCore says about a mistake. It names a part of the solver, which is Claude's own.
    private static func plain(_ text: String) -> String { String(text.unicodeScalars.filter { $0.isASCII && $0.value >= 32 }.map(Character.init).prefix(140)) }

    static func array(_ json: String) -> [Any]? { (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [Any] }

    private static func list(_ all: [String]) -> String { "[" + all.map { "'\($0)'" }.joined(separator: ",") + "]" }

    /// A text as JavaScript source.
    private static func quoted(_ text: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [text])
        let list = data.map { String(decoding: $0, as: UTF8.self) } ?? "[\"null\"]"
        // These two end a line in a script, and not in JSON.
        return String(list.dropFirst().dropLast()).replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    private static func memory() -> UInt64 {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }
}

/// What there is of a solver before it runs: from Claude's reply or from the shelf.
struct SolverText: Equatable, Sendable {
    let name: String, code: String
}

/// What is wrong with a solver, in words that Claude can mend it by.
enum SolverTrouble: Error, Equatable {
    case none(String)
    case missing(String)
    case broken(String, in: String)
    case tooSlow(Double, in: String)
    case tooMuch(in: String)
    /// What a function gave is not what it has to give.
    case odd(String, in: String)
    case breaksRules(move: String, number: Int, from: String)
    case noMove(String)
    case notSolved(String)
    case wrongCount(got: Int, wanted: Int, after: Int)
    case noEngine(String, from: String)
    case stopped

    /// Nothing is wrong with the solver itself.
    var isPassing: Bool {
        switch self {
        case .stopped, .noEngine, .none: true
        default: false
        }
    }

    var words: String {
        switch self {
        case let .none(name): return "There is no solver called \"\(name)\" yet: send a solver line."
        case let .missing(name): return "The solver has no \(name)."
        case let .broken(what, name): return "\(name) broke off: \(what)."
        case let .tooSlow(seconds, name): return "\(name) took longer than \(Int(seconds.rounded(.up))) s: search more cleverly."
        case let .tooMuch(name): return "\(name) used too much memory: search more cleverly."
        case let .odd(what, name): return "\(name) gave something odd: \(what)."
        case let .breaksRules(move, number, from): return "Move \(number) of solve, \(move), breaks the rules of after, from \(from). One of the two is wrong, or the board was read wrong."
        case let .noMove(board): return "solve found no move and won says it is not over, from \(board). The solver is wrong, or a cell or clue was read wrong."
        case let .notSolved(board): return "The moves of solve lead to \(board), and won says that is not solved."
        case let .wrongCount(got, wanted, after): return "replies gives \(got) positions after \(after) move\(after == 1 ? "" : "s") in a test, and it should be \(wanted)."
        case let .noEngine(name, from): return "\(name) isn't on this Mac, has ended, or gives no legal move from \(from). If the board is right, write solve into the solver as well, a short search with the same moves."
        case .stopped: return "It was stopped."
        }
    }
}
