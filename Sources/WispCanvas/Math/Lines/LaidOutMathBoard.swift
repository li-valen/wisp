import CoreGraphics
import WispMath

/// Lines of math with everything in its place, in points with the origin at the top left. Safe to make on any thread.
public struct LaidOutMathBoard: Equatable, Sendable {
    /// A formula, or a part of one.
    struct Formula: Sendable {
        let layout: MathLayout
        /// The left end of its baseline.
        let origin: CGPoint
        let em: CGFloat

        /// Around its ink, however far slanted letters reach.
        var ink: CGRect {
            guard let bounds = layout.inkBounds() else { return frame }
            return CGRect(x: origin.x + bounds.minX * em, y: origin.y - bounds.maxY * em, width: bounds.width * em, height: bounds.height * em)
        }

        /// The room it has in a line.
        var frame: CGRect {
            let edge = MathRenderer.displayWeight / 2
            return CGRect(
                x: origin.x - edge * em, y: origin.y - (layout.ascent + edge) * em,
                width: (layout.width + edge * 2) * em, height: (layout.ascent + layout.descent + edge * 2) * em
            )
        }

        func moved(by offset: CGPoint) -> Formula { Formula(layout: layout, origin: origin + offset, em: em) }
    }

    struct Words: Sendable {
        let text: LabelText
        let corner: CGPoint
        let scale: CGFloat
        var frame: CGRect { CGRect(x: corner.x, y: corner.y, width: text.size.width * scale, height: text.size.height * scale) }

        func moved(by offset: CGPoint) -> Words { Words(text: text, corner: corner + offset, scale: scale) }
    }

    struct Row: Sendable, Identifiable {
        let id: String
        /// As wide as everything on the board.
        let frame: CGRect
        let formulas: [Formula]
        /// Where the main relation is. The same in every row that has one.
        let relation: CGFloat?
        /// The line as words, when its LaTeX could not be read.
        let words: Words?
        let note: Words?

        /// Around the ink of the line. Only for the one that is ringed, because it takes a small picture.
        var ink: CGRect { (formulas.map(\.ink) + (words.map { [$0.frame] } ?? [])).reduce(.null) { $0.union($1) } }

        /// Around the line without its note.
        var math: CGRect { (formulas.map(\.frame) + (words.map { [$0.frame] } ?? [])).reduce(.null) { $0.union($1) } }

        func moved(by offset: CGPoint) -> Row {
            Row(
                id: id, frame: frame.offsetBy(dx: offset.x, dy: offset.y), formulas: formulas.map { $0.moved(by: offset) },
                relation: relation.map { $0 + offset.x }, words: words?.moved(by: offset), note: note?.moved(by: offset)
            )
        }
    }

    public let board: MathBoard
    /// The sheet of paper.
    public let size: CGSize
    /// The room that the layout was given.
    let room: CGSize
    let rows: [Row]
    /// Where the line between the math and its reasons is, or nil without reasons or on a narrow board.
    let margin: CGFloat?
    /// The size of the formulas.
    public let em: CGFloat

    /// The line that the voice is on.
    var focused: Row? { rows.first { $0.id == board.focusedID } }

    /// Everything here follows from these.
    public static func == (a: LaidOutMathBoard, b: LaidOutMathBoard) -> Bool {
        a.size == b.size && a.room == b.room && a.em == b.em && a.margin == b.margin && a.board == b.board && a.rows.map(\.frame) == b.rows.map(\.frame)
    }
}

// MARK: - The sheet around it

public extension LaidOutMathBoard {
    /// The board while it streams in, on a sheet that hugs it. It grows to the right and down, and lines stay where they are.
    func growing() -> LaidOutMathBoard { onSheet(isCentered: false) }

    /// The board when it has stopped growing: as large as its room allows, on a sheet that is then cut down to it.
    func settled() -> LaidOutMathBoard { MathBoardLayout.layout(board, in: room, isSettled: true).onSheet(isCentered: true) }

    private func onSheet(isCentered: Bool) -> LaidOutMathBoard {
        let content = rows.reduce(CGRect.null) { $0.union($1.frame) }
        guard let sheet = MathSheet(content: content, title: board.title, room: room) else { return self }
        let offset = CGPoint(x: isCentered ? sheet.centered.x : sheet.leading.x, y: sheet.leading.y)
        return LaidOutMathBoard(
            board: board, size: sheet.size, room: room, rows: rows.map { $0.moved(by: offset) }, margin: margin.map { $0 + offset.x }, em: em
        )
    }
}
