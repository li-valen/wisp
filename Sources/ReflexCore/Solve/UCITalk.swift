/// The words of UCI, which most chess engines speak. Everything that comes back is checked: an engine is somebody else's program.
public struct UCITalk: Sendable {
    public private(set) var lines: [Int: EngineAnswer.Line] = [:]
    public init() {}

    /// What to send before a position, and the position itself.
    public static func question(_ question: EngineQuestion, options: Set<String>) -> [String] {
        let isStrong = question.level == nil, level = question.level ?? 0
        var all = ["setoption name MultiPV value \(question.lines)"]
        if options.contains("UCI_LimitStrength") { all.append("setoption name UCI_LimitStrength value \(isStrong || level < weakest ? "false" : "true")") }
        if !isStrong, level >= weakest, options.contains("UCI_Elo") { all.append("setoption name UCI_Elo value \(min(level, 3_190))") }
        // Below what it can do by rating it makes mistakes by this, down to those of somebody who has just learned it.
        if options.contains("Skill Level") { all.append("setoption name Skill Level value \(isStrong || level >= weakest ? 20 : max(0, (level - 400) / 230))") }
        let depth = !isStrong && level < 800 ? " depth 2" : ""
        return all + ["position fen \(question.position)", "go movetime \(max(20, Int(question.seconds * 1_000)))\(depth)" + (question.only.map { " searchmoves \($0)" } ?? "")]
    }

    private static let weakest = 1_320

    /// Two squares, and what a pawn turns into.
    public static func isMove(_ text: String) -> Bool {
        let all = Array(text.utf8), isSquare = { (at: Int) in (97...122).contains(all[at]) && (49...57).contains(all[at + 1]) }
        return (all.count == 4 || all.count == 5 && (97...122).contains(all[4])) && isSquare(0) && isSquare(2)
    }

    /// Takes one line of what it says.
    /// - Returns: The answer, once that is through.
    public mutating func take(_ line: String) -> EngineAnswer? {
        let words = line.prefix(4_000).split(separator: " ").map(String.init)
        if words.first == "info" { note(words) }
        guard words.count > 1, words[0] == "bestmove", Self.isMove(words[1]) else { return nil }
        return EngineAnswer(best: words[1], lines: lines.sorted { $0.key < $1.key }.map(\.value))
    }

    private mutating func note(_ words: [String]) {
        guard let start = words.firstIndex(of: "pv"), !words.contains("upperbound"), !words.contains("lowerbound") else { return }
        let value = { (name: String) -> Int? in words.firstIndex(of: name).flatMap { words.indices.contains($0 + 1) && $0 < start ? Int(words[$0 + 1]) : nil } }
        let moves = Array(words[(start + 1)...].prefix { Self.isMove($0) }.prefix(12)), index = value("multipv") ?? 1
        guard !moves.isEmpty, (1...5).contains(index) else { return }
        lines[index] = EngineAnswer.Line(moves: moves, score: value("cp"), mate: value("mate"))
    }
}
