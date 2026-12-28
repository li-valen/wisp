import CoreGraphics

/// Puts the lines of a board of text under each other. A pure function, so it can run off the main thread.
///
/// Type keeps its size until the text has no room any more. Paper with text gets longer and not wider.
public enum TextPageLayout {
    /// Longer lines are hard to read.
    public static let widest: CGFloat = 680
    /// Between code and the sides of its card.
    static let codeInset: CGFloat = 14
    static let cornerRadius: CGFloat = 10

    /// The sheet that a new board opens with. One command is often all there is.
    public static func openingHeight(of page: TextPage) -> CGFloat { page.lines.first?.content.kind == .code ? 200 : 330 }

    static func layout(_ board: MathBoard, in size: CGSize) -> LaidOutText {
        let area = Page(size: size, title: board.title).area
        guard !area.isEmpty else { return LaidOutText(board: board, size: size, room: size, rows: [], cards: [], em: 0) }
        let column = column(for: board.page, area)
        return LaidOutText(board: board, size: size, room: size, rows: column.rows, cards: column.cards, em: column.faces.em)
    }

    private static let smallestStep = 14

    /// In the largest type that has room.
    private static func column(for page: TextPage, _ area: CGRect) -> Column {
        TextFaces.sizes.lazy.map { Column(page, $0, area) }.first(where: \.isFitting)
            ?? (1 ... smallestStep).lazy.map { Column(page, TextFaces.tiny($0), area) }.first(where: \.isFitting)
            ?? Column(page, TextFaces.tiny(smallestStep), area)
    }

    /// Loads the fonts, so that no board waits for them.
    static func warmUp() {
        let lines = [
            TextLine(.heading, "Then"), TextLine(.step(1), "One **or** `two`"), TextLine(.point, "A point"), TextLine(.paragraph, "Words"),
            TextLine(.code, "swift test"),
        ]
        let board = MathBoard(kind: .text, title: "Text").applying(.text(lines))
        for faces in TextFaces.sizes { _ = Column(board.page, faces, CGRect(x: 0, y: 0, width: 300, height: 900)) }
        _ = layout(board, in: CGSize(width: widest, height: 600)).elements(.light)
    }
}

/// A page in one size of type.
private struct Column {
    /// Between two lines, in em.
    private enum Gap {
        static let paragraph: CGFloat = 0.62, listed: CGFloat = 0.36, beforeHeading: CGFloat = 1.05, afterHeading: CGFloat = 0.32
        static let card: CGFloat = 0.7, codeInset: CGFloat = 0.62
        /// The smallest type is for a text that has hardly any room, so its lines move together.
        static let dense: CGFloat = 0.6
    }

    let faces: TextFaces
    let rows: [LaidOutText.Row]
    let cards: [LaidOutText.Card]
    let isFitting: Bool

    init(_ page: TextPage, _ faces: TextFaces, _ area: CGRect) {
        let em = faces.em * (faces.em > TextFaces.smallest.em ? 1 : Gap.dense)
        var (rows, y, before) = ([LaidOutText.Row](), area.minY, TextLine.Kind?.none)
        for line in page.lines {
            let set = TextSetter.set(line.content, faces, width: area.width)
            y += Self.gap(before, line.content.kind) * em
            rows.append(.init(id: line.id, kind: line.content.kind, frame: CGRect(origin: CGPoint(x: area.minX, y: y), size: set.size), line: set))
            y += set.size.height
            before = line.content.kind
        }
        self.faces = faces
        self.rows = rows
        cards = Self.cards(under: rows, area, inset: Gap.codeInset * em)
        isFitting = max(y, cards.last?.frame.maxY ?? 0) <= area.maxY + 0.01
    }

    private static func gap(_ before: TextLine.Kind?, _ next: TextLine.Kind) -> CGFloat {
        let inset = (before == .code) != (next == .code) ? Gap.codeInset : 0
        guard let before else { return inset }
        switch (before, next) {
        case (.code, .code): return 0
        case (_, .heading): return inset + Gap.beforeHeading
        case (.heading, _): return inset + Gap.afterHeading
        case (.code, _), (_, .code): return inset + Gap.card
        default: return before.isListed && next.isListed ? Gap.listed : Gap.paragraph
        }
    }

    private static func cards(under rows: [LaidOutText.Row], _ area: CGRect, inset: CGFloat) -> [LaidOutText.Card] {
        let runs = rows.reduce(into: [[LaidOutText.Row]]()) { runs, row in
            if row.kind != .code || runs.isEmpty { runs.append([]) }
            if row.kind == .code { runs[runs.count - 1].append(row) }
        }
        return runs.compactMap { run in
            guard let first = run.first, let last = run.last else { return nil }
            let top = first.frame.minY - inset
            return .init(id: first.id, frame: CGRect(x: area.minX, y: top, width: area.width, height: last.frame.maxY + inset - top))
        }
    }
}
