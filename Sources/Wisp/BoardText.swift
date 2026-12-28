import Foundation
import WispCanvas
import WispVisuals

/// An open board as text for Claude, who gets no picture of it. These are the draw lines that would make the same board, so
/// a change such as "add a step after this" can name its nodes.
enum BoardText {
    /// What only the person can do with a board. Without this, Claude says that it cannot save one, and not how it is done.
    static let buttons = "The buttons above a board save it as a picture, copy it, copy its math as LaTeX, pin it or close it. The person clicks them."

    /// Only goes along with a text, which has no names for its lines but their numbers.
    static let changingText = "A line sent again with its number is replaced, and removed if it is \"\"."

    static let open = "The board that is open now, as draw lines:"
    /// For a text from before Wisp was started again.
    static let closed = "The board of your last answer, as draw lines. It is closed, and opens again when you change it:"

    /// What goes in front of a question while a board is open. `others` are the titles of the boards beside it.
    /// - Parameter step: Where the person left the movement on a stage.
    static func note(for board: LiveVisual, besides others: [String] = [], opening: String = open, leftAt step: Int? = nil) -> String {
        if let stage = board.stage {
            return StageText.note(for: stage, unread: board.unread, problems: board.problems, stoppedAt: step) + "\n" + buttons + besides(others)
        }
        return note(as: lines(of: board), ways: board.page == nil ? buttons : changingText + " " + buttons, besides: others, opening: opening)
    }

    static func note(as lines: [String], ways: String, besides others: [String], opening: String = open) -> String {
        opening + "\n" + lines.joined(separator: "\n") + "\n" + ways + besides(others)
    }

    private static func besides(_ others: [String]) -> String {
        let titles = others.filter { !$0.isEmpty }.map(quoted)
        guard !titles.isEmpty else { return "" }
        return "\nAlso open: \(titles.joined(separator: ", ")). To change one of these, draw all of it again, with that title in @board."
    }

    static func lines(of board: LiveVisual) -> [String] {
        board.stage.map(StageText.lines) ?? (board.hasMath ? board.math.drawLines : lines(of: board.ink))
    }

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

/// Finds the open board that a question is about. When in doubt it is about one: the cost is a few more words for Claude and a
/// board that stays up, while the other mistake would leave "add a step after this" without an answer.
///
/// The words are English. In another language, a question has to name something that is on the board.
enum BoardQuestion {
    /// These are about a board, but do not say which one.
    private static let boardWords: Set<String> = [
        "board", "diagram", "drawing", "chart", "graph", "timeline", "tree", "cycle", "flow", "flowchart", "comparison",
        "step", "steps", "node", "nodes", "box", "boxes", "arrow", "arrows", "bar", "bars", "column", "columns", "branch",
        "line", "lines", "curve", "plot", "grid", "picture", "animation", "matrix", "equation", "formula", "proof", "map", "maps", "object",
        "add", "insert", "remove", "change", "rename", "move", "swap", "replace", "connect", "expand", "simplify", "simpler",
    ]
    private static let followUps: Set<String> = [
        "this", "that", "it", "these", "those", "first", "second", "third", "last", "next", "after", "before",
    ]
    /// Found in many questions and on many boards, so they name nothing.
    private static let commonWords: Set<String> = [
        "about", "again", "because", "could", "does", "explain", "from", "have", "here", "into", "just", "like", "make", "mean", "means",
        "more", "most", "need", "only", "please", "should", "show", "some", "tell", "than", "them", "then", "there", "they", "want", "what",
        "when", "where", "which", "will", "with", "work", "works", "would", "your",
    ]
    /// A follow-up such as "What does that mean?" is short. In a longer question the same words mean little.
    private static let longestFollowUp = 7
    private static let shortestName = 4
    /// A word of the title says more than all the words on the board.
    private static let titleWeight = 1000

    /// The place of that board in the list. The one that the question names comes first, by its title or else by what is on it.
    /// Otherwise it is the one under the pointer, or the newest. Nil when the question seems to be about none.
    static func subject(of question: String, among boards: [LiveVisual], underPointer: Int? = nil) -> Int? {
        let asked = words(in: question)
        let scores = boards.map { score(of: $0, in: Set(asked)) }
        if let best = scores.max(), best > 0 { return scores.lastIndex(of: best) }
        return isAboutSomeBoard(asked) ? underPointer ?? boards.indices.last : nil
    }

    private static func isAboutSomeBoard(_ asked: [String]) -> Bool {
        asked.contains(where: boardWords.contains) || (asked.count <= longestFollowUp && asked.contains(where: followUps.contains))
    }

    /// How well the words of a question name a board.
    private static func score(of board: LiveVisual, in asked: Set<String>) -> Int {
        let contents = board.stage.map(StageText.names) ?? (names(on: board.ink) + board.math.spokenNames)
        return telling([board.title]).intersection(asked).count * titleWeight + telling(contents).intersection(asked).count
    }

    private static func telling(_ texts: [String]) -> Set<String> {
        Set(texts.flatMap(words).filter { $0.count >= shortestName })
            .subtracting(boardWords).subtracting(followUps).subtracting(commonWords)
    }

    private static func names(on board: Board) -> [String] {
        board.nodes.map(\.text) + board.groups.map(\.title) + board.bars.map(\.label) + board.dots.map(\.label)
            + board.columns.flatMap { [$0.title] + $0.items }
    }

    private static func words(in text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
