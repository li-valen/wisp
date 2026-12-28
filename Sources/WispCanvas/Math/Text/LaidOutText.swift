import CoreGraphics
import WispMath

/// A board of text with everything in its place, in points with the origin at the top left. Safe to make on any thread.
public struct LaidOutText: Equatable, Sendable {
    struct Row: Sendable, Identifiable {
        let id: String
        let kind: TextLine.Kind
        /// From the left edge of the text to the end of the longest row.
        let frame: CGRect
        let line: SetTextLine

        /// Where the words are on the paper.
        var words: [SetTextLine.Words] { line.words.map { $0.moved(by: frame.origin) } }
        var sign: SetTextLine.Words? { line.sign?.moved(by: frame.origin) }
        var dot: CGPoint? { line.dot.map { $0 + frame.origin } }
    }

    /// What lies under lines of code that follow each other. As wide as the text, so that it only gets longer.
    struct Card: Equatable, Sendable, Identifiable {
        /// That of the first line on it.
        let id: String
        let frame: CGRect
    }

    let board: MathBoard
    /// The sheet of paper.
    public let size: CGSize
    /// The room that the layout was given.
    let room: CGSize
    let rows: [Row]
    let cards: [Card]
    /// The size of the words, in points.
    public let em: CGFloat

    public var title: String { board.title }
    /// False when there is more on it than a board can hold in type that can be read.
    public var isReadable: Bool { em >= TextFaces.smallest.em }

    /// Everything here follows from these.
    public static func == (a: LaidOutText, b: LaidOutText) -> Bool {
        a.size == b.size && a.room == b.room && a.em == b.em && a.board == b.board && a.rows.map(\.frame) == b.rows.map(\.frame)
    }

    /// The board on a sheet that hugs it. Lines stay where they are, and the sheet only gets longer.
    func growing() -> LaidOutText {
        let content = (rows.map(\.frame) + cards.map(\.frame)).reduce(CGRect.null) { $0.union($1) }
        guard let sheet = MathSheet(content: content, title: title, room: room) else { return self }
        return LaidOutText(board: board, size: sheet.size, room: room, rows: rows, cards: cards, em: em)
    }

    /// What VoiceOver says for the whole board.
    var spokenSummary: String { ([MathText.spoken(title)] + board.page.spokenNames).filter { !$0.isEmpty }.joined(separator: ". ") }
}

extension LaidOutText {
    /// Close enough together that no loop fits between two of them.
    private static let middleGap: CGFloat = 12

    /// What a circle can go around: any piece of a line means the line.
    var parts: [BoardPart] {
        rows.filter { !$0.words.isEmpty }.map { row in
            let content = board.page.lines.first { $0.id == row.id }?.content.text ?? ""
            let middles = row.words.flatMap { words in
                stride(from: words.frame.minY + row.line.rowHeight / 2, to: words.frame.maxY, by: row.line.rowHeight).flatMap { y in
                    stride(from: words.frame.minX + Self.middleGap / 2, to: max(words.frame.maxX, words.frame.minX + Self.middleGap), by: Self.middleGap)
                        .map { CGPoint(x: $0, y: y) }
                }
            }
            return BoardPart(kind: .line, id: row.id, text: content, frame: row.frame, middles: middles)
        }
    }
}
