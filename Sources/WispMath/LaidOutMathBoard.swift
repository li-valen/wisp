import CoreGraphics

/// A math board with everything in its place. Safe to make on any thread and to keep.
public struct LaidOutMathBoard: Equatable, Sendable {
    /// A formula, or a part of one.
    struct Formula: Sendable {
        let layout: MathLayout
        /// The left end of its baseline.
        let origin: CGPoint
        let em: CGFloat

        /// Around its ink.
        var frame: CGRect {
            let edge = MathRenderer.standardWeight / 2
            return CGRect(
                x: origin.x - edge * em, y: origin.y - (layout.ascent + edge) * em,
                width: (layout.width + edge * 2) * em, height: (layout.ascent + layout.descent + edge * 2) * em
            )
        }
    }

    struct Words: Sendable {
        let block: MathTextBlock
        let corner: CGPoint
        let scale: CGFloat
        var frame: CGRect { CGRect(x: corner.x, y: corner.y, width: block.size.width * scale, height: block.size.height * scale) }
    }

    struct Row: Sendable, Identifiable {
        let id: String
        /// The whole width of the board, so rows can be filled with color.
        let frame: CGRect
        let formulas: [Formula]
        /// Where the main relation is. The same in every row that has one.
        let relation: CGFloat?
        /// The line as words, when its LaTeX could not be read.
        let words: Words?
        let note: Words?
    }

    public let board: MathBoard
    public let size: CGSize
    public let isSettled: Bool
    /// Whether some math is still plain text because the font is loading. Lay out again after `MathRenderer.warmUp()`.
    public let isProvisional: Bool

    let title: Words?
    let rows: [Row]
    /// The block behind the notes, or nil without notes or on a narrow board.
    let notes: CGRect?
    /// The size of the formulas.
    let em: CGFloat

    /// The line the voice is on: the one in focus, or the newest.
    var emphasis: String? { hasFocus ? board.focusedID : rows.last?.id }
    /// Whether the other lines step back.
    var isQuiet: Bool { hasFocus && rows.count > 1 }
    private var hasFocus: Bool { rows.contains { $0.id == board.focusedID } }

    /// Everything here follows from these.
    public static func == (a: LaidOutMathBoard, b: LaidOutMathBoard) -> Bool {
        a.size == b.size && a.isSettled == b.isSettled && a.isProvisional == b.isProvisional && a.board == b.board && a.em == b.em
    }
}

// MARK: - Between two layouts

extension LaidOutMathBoard {
    /// This board on its way from another: what both have glides, the rest is in place.
    func blended(from old: LaidOutMathBoard, _ part: CGFloat) -> LaidOutMathBoard {
        let known = Dictionary(old.rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * part }
        let edge = notes.map { new in mix(old.notes?.minX ?? size.width, new.minX) }
        return LaidOutMathBoard(
            board: board, size: size, isSettled: isSettled, isProvisional: isProvisional, title: title,
            rows: rows.map { row in known[row.id].map { row.blended(from: $0, part) } ?? row },
            notes: notes.map { CGRect(x: edge ?? $0.minX, y: $0.minY, width: size.width - (edge ?? $0.minX), height: $0.height) },
            em: mix(old.em, em)
        )
    }
}

private extension LaidOutMathBoard.Row {
    func blended(from old: Self, _ part: CGFloat) -> Self {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * part }
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: mix(a.x, b.x), y: mix(a.y, b.y)) }
        func words(_ new: LaidOutMathBoard.Words?, _ old: LaidOutMathBoard.Words?) -> LaidOutMathBoard.Words? {
            guard let new, let old else { return new }
            // The new block may break elsewhere, so it is only scaled to the height of the old one's lines.
            let from = old.scale * old.block.baseline / max(new.block.baseline, 1)
            return .init(block: new.block, corner: mix(old.corner, new.corner), scale: mix(from, new.scale))
        }
        let isSame = old.formulas.count == formulas.count
        return Self(
            id: id,
            frame: CGRect(x: 0, y: mix(old.frame.minY, frame.minY), width: mix(old.frame.width, frame.width), height: mix(old.frame.height, frame.height)),
            formulas: isSame ? zip(formulas, old.formulas).map { .init(layout: $0.layout, origin: mix($1.origin, $0.origin), em: mix($1.em, $0.em)) } : formulas,
            relation: relation.map { new in old.relation.map { mix($0, new) } ?? new },
            words: words(self.words, old.words), note: words(note, old.note)
        )
    }
}
