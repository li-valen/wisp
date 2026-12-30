import Foundation

/// A solver that Claude has written for something with rules: `@do solver "sudoku" {after(s,m){…},solve(s){…},…}`. Nothing happens on the screen for it. Wisp
/// tries it out while the reply goes on, and a program that plays asks for it by its name. HANDS.md, section 13, has the rules.
public struct SolverOrder: Equatable, Sendable {
    static let verb = "solver"
    static let codeBytes = 14_000

    /// What it is for. Never a site: the same solver is looked up by it the next time.
    public let name: String
    /// A JavaScript object with functions. It only ever comes from Claude's own reply.
    public let code: String

    /// Nil if the name is none, or the code is missing or too long.
    public init?(name: String, code: String) {
        guard let name = Self.name(name), !code.isEmpty, code.utf8.count <= Self.codeBytes else { return nil }
        (self.name, self.code) = (name, code)
    }

    /// Small letters, digits and single spaces, four words at most. Claude reads the names of those that were kept, so there is no room in one for a sentence.
    public static func name(_ text: String) -> String? {
        let words = text.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let name = words.prefix(4).joined(separator: " ")
        return name.isEmpty || name.count > 40 ? nil : name
    }

    static func isMeant(in line: String, mark: StepMark) -> Bool {
        let words = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        return words.count > 1 && words[0] == mark.text && words[1].lowercased() == verb
    }

    init?(line: String, mark: StepMark) {
        guard Self.isMeant(in: line, mark: mark) else { return nil }
        let head = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard head.count == 3, case let rest = head[2].drop(while: { $0 == " " }), rest.first == "\"", let end = rest.dropFirst().firstIndex(of: "\"") else { return nil }
        self.init(name: String(rest[rest.index(after: rest.startIndex)..<end]), code: rest[rest.index(after: end)...].trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// What there already is for games and puzzles on this Mac, so that Claude knows what it need not write. Nil in a turn whose words ask for nothing of the kind.
public struct SolvingHelp: Equatable, Sendable {
    /// A solver from an earlier time, with the names that its board has and what else it wants to know.
    public struct Kept: Equatable, Sendable {
        public let name: String, letters: [String], facts: [String]
        public init(name: String, letters: [String], facts: [String]) { (self.name, self.letters, self.facts) = (name, letters, facts) }

        /// Only what cannot be a sentence.
        var line: String {
            let letters = letters.filter { $0.count <= 4 && !$0.contains(where: \.isWhitespace) }.prefix(20).joined(separator: " ")
            let facts = facts.filter { $0.count <= 16 && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") } }.prefix(8).joined(separator: ", ")
            return "\"\(name)\"" + (letters.isEmpty ? "" : " (see: \(letters)") + (facts.isEmpty ? "" : "; have: \(facts)") + (letters.isEmpty ? "" : ")")
        }
    }

    public let kept: [Kept]
    /// Engines that are installed.
    public let engines: [String]

    public init(kept: [Kept] = [], engines: [String] = []) { (self.kept, self.engines) = (kept, engines) }
}
