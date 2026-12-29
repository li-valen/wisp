import WispCanvas
import WispCore
import WispVisuals

/// What the person marked while asking, in words for Claude. It goes in front of the question.
///
/// Pictures never show Wisp's windows, so a mark on a board says what it is around, and never where it is.
struct TraceNote {
    enum Place: Equatable {
        /// In pixels of the picture of this screen, which is counted from 1.
        case screen(Int, x: Int, y: Int, width: Int, height: Int, isLine: Bool)
        /// Without parts it is the whole board, or what is in an area of a stage.
        case board(title: String, parts: [BoardPart], area: String? = nil)
        /// One loop around several of them.
        case boards(titles: [String])
    }

    /// In the order they were made, each with its number.
    let places: [(number: Int, place: Place)]
    let hasCloseUps: Bool

    /// Nil when nothing was marked.
    var text: String? {
        guard !places.isEmpty else { return nil }
        let lines = places.map { "\($0.number). \(Self.words(for: $0.place))" }
        let isOnScreen = places.contains { if case .screen = $0.place { true } else { false } }
        let closing = [
            "\"This\", \"that\" and \"here\" probably mean these places, if that fits the question.",
            isOnScreen ? "On a screen, a place is x y w h in whole pixels of that screen's picture." : nil,
            hasCloseUps ? "Close-ups follow the pictures." : nil,
        ]
        return (["While asking, the person marked with the pointer, in this order:"] + lines + [closing.compactMap { $0 }.joined(separator: " ")])
            .joined(separator: "\n")
    }

    /// What is written under the close-up of a mark. Its own size follows.
    static func label(forCloseUp number: Int) -> String {
        "Close-up of mark \(number). Draw lines still use the pixels of the whole picture, never those of this close-up"
    }

    /// A circled board that the question is not about in the first place. The one it is about goes in front of this.
    static func reading(_ board: LiveVisual) -> String {
        "This board was circled as well. Its draw lines are only for reading, and new ones go on the board above:\n"
            + BoardText.lines(of: board).joined(separator: "\n")
    }

    /// A board that they mean by something they say to a task.
    static func meaning(_ board: LiveVisual) -> String {
        "They mean this board of yours. Its draw lines are only for reading:\n" + BoardText.lines(of: board).joined(separator: "\n")
    }

    private static func words(for place: Place) -> String {
        switch place {
        case let .screen(screen, x, y, width, height, isLine):
            return "\(x) \(y) \(width) \(height) on screen \(screen)" + (isLine ? ", a line of text" : "")
        case let .board(title, parts, area):
            let found = (parts.isEmpty ? [] : [list(parts.map(words))]) + (area.map { ["around \($0)"] } ?? [])
            return found.isEmpty ? all(of: title) : "on the board \(ReplySplitter.quoted(title)): " + found.joined(separator: ", ")
        case let .boards(titles): return list(titles.map(all))
        }
    }

    private static func all(of title: String) -> String { "all of the board \(ReplySplitter.quoted(title))" }

    private static func words(for part: BoardPart) -> String {
        let text = ReplySplitter.quoted(part.text)
        switch part.kind {
        case .node: return "node \(part.id) \(text)"
        case .object: return "object \(part.id) \(text)"
        case .line: return "line \(part.id) \(text)"
        case let .item(column): return "the item \(text) under \(ReplySplitter.quoted(column))"
        case .bar: return "the bar \(text)"
        case .dot: return "the dot \(text)"
        case .figure: return part.text
        case let .link(from, to): return "the arrow from \(from) to \(to)" + (part.text.isEmpty ? "" : " \(text)")
        }
    }

    private static func list(_ words: [String]) -> String {
        words.count < 2 ? words.joined() : words.dropLast().joined(separator: ", ") + " and " + words[words.count - 1]
    }
}
