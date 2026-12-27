import Foundation
import WispCanvas

/// An open board as text for Claude, who gets no picture of it. These are the draw lines that would make the same board, so
/// a change such as "add a step after this" can name its nodes.
enum BoardText {
    /// What goes in front of a question about the board.
    static func note(for board: LiveBoard) -> String {
        "The board that is open now, as draw lines:\n" + lines(of: board).joined(separator: "\n")
    }

    static func lines(of board: LiveBoard) -> [String] { board.hasMath ? board.math.drawLines : lines(of: board.ink) }

    static func lines(of board: Board) -> [String] {
        let axis = board.xAxis.isEmpty && board.yAxis.isEmpty ? [] : ["@axis \(quoted(board.xAxis)) \(quoted(board.yAxis))"]
        return ["@board \(board.kind.rawValue) \(quoted(board.title))"] + axis
            + board.nodes.map { "@node \($0.id) \(quoted($0.text)) \($0.kind.rawValue)" }
            + board.drawableEdges.map { "@edge \($0.from) \($0.to)" + ($0.label.isEmpty ? "" : " " + quoted($0.label)) }
            + board.groups.map { "@group \($0.id) \(quoted($0.title)) \($0.members.joined(separator: " "))" }
            + board.bars.map { "@bar \(quoted($0.label)) \(number($0.value))" }
            + board.dots.map { "@dot \(quoted($0.label)) \(number($0.x)) \(number($0.y))" }
            + board.columns.flatMap { ["@col \(quoted($0.title))"] + $0.items.map { "@item \(quoted($0))" } }
            + focus(on: board)
    }

    private static func focus(on board: Board) -> [String] {
        guard let id = board.focusedID else { return [] }
        return ["@focus " + (board.nodes.contains { $0.id == id } ? id : quoted(id))]
    }

    private static func quoted(_ text: String) -> String { ReplySplitter.quoted(text) }

    private static func number(_ value: Double) -> String {
        let text = String(value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}

/// Decides whether a question is about the board that is open. When in doubt it is: the cost is a few more words for Claude
/// and a board that stays up, while the other mistake would leave "add a step after this" without an answer.
///
/// The words are English. In another language, a question has to name something that is on the board.
enum BoardQuestion {
    private static let boardWords: Set<String> = [
        "board", "diagram", "drawing", "chart", "graph", "timeline", "tree", "cycle", "flow", "flowchart", "comparison",
        "step", "steps", "node", "nodes", "box", "boxes", "arrow", "arrows", "bar", "bars", "column", "columns", "branch",
        "line", "lines", "matrix", "equation", "formula", "proof", "map", "maps", "object",
        "add", "insert", "remove", "change", "rename", "move", "swap", "replace", "connect", "expand", "simplify", "simpler",
    ]
    private static let followUps: Set<String> = [
        "this", "that", "it", "these", "those", "first", "second", "third", "last", "next", "after", "before",
    ]
    /// A follow-up such as "What does that mean?" is short. In a longer question the same words mean little.
    private static let longestFollowUp = 7
    private static let shortestName = 4

    static func isAbout(_ board: LiveBoard, _ question: String) -> Bool {
        let asked = words(in: question)
        if asked.contains(where: boardWords.contains) { return true }
        if asked.count <= longestFollowUp, asked.contains(where: followUps.contains) { return true }
        let names = Set((names(on: board.ink) + board.math.spokenNames).flatMap(words).filter { $0.count >= shortestName })
        return asked.contains(where: names.contains)
    }

    private static func names(on board: Board) -> [String] {
        [board.title] + board.nodes.map(\.text) + board.groups.map(\.title) + board.bars.map(\.label)
            + board.dots.map(\.label) + board.columns.flatMap { [$0.title] + $0.items }
    }

    private static func words(in text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
