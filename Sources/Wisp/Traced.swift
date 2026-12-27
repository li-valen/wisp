import CoreGraphics
import WispCanvas
import WispCore

/// What the person marked during one question. Kept in memory until the answer is over.
struct Traced: Sendable {
    struct Item: Sendable {
        let mark: PointerMark
        /// The open board that it is on. Nil for a place on the screen.
        let board: OpenBoard?
    }

    static let nothing = Traced([], on: [])

    /// In the order they were made. The first one is mark 1.
    let items: [Item]
    /// Sent after the pictures of the screens, never among them: those are numbered.
    var closeUps: [ScreenImage] = []

    /// `boards` are the open ones, the topmost last.
    init(_ marks: [PointerMark], on boards: [OpenBoard]) {
        items = marks.map { mark in Item(mark: mark, board: boards.last { $0.isUnder(mark) }) }
    }

    /// The board that the question is about.
    var board: OpenBoard.ID? { items.last { $0.board != nil }?.board?.id }

    /// The marks that are places on a screen, by their number.
    var places: [(number: Int, area: CGRect)] {
        items.enumerated().filter { $0.element.board == nil }.map { ($0.offset + 1, $0.element.mark.frame) }
    }

    func note(on screens: [CapturedScreen]) -> String? {
        let places = items.enumerated().compactMap { index, item in
            (item.board.map { Self.place(of: item.mark, on: $0) } ?? Self.place(of: item.mark, on: screens)).map { (index + 1, $0) }
        }
        return TraceNote(places: places, hasCloseUps: !closeUps.isEmpty).text
    }

    /// On the screen that has most of it. Nil when that is gone.
    private static func place(of mark: PointerMark, on screens: [CapturedScreen]) -> TraceNote.Place? {
        let shares = screens.map { $0.displayFrame.intersection(mark.frame).area }
        guard let most = shares.max(), most > 0, let index = shares.firstIndex(of: most) else { return nil }
        let screen = screens[index]
        return PictureSpace.pixels(of: mark.frame, image: screen.image.size, displayFrame: screen.displayFrame).map { pixels in
            .screen(
                index + 1, x: Int(pixels.minX.rounded()), y: Int(pixels.minY.rounded()), width: Int(pixels.width.rounded()),
                height: Int(pixels.height.rounded()), isLine: mark.shape == .line
            )
        }
    }

    private static func place(of mark: PointerMark, on board: OpenBoard) -> TraceNote.Place {
        .board(title: board.board.title, parts: board.parts(in: mark))
    }
}

// MARK: - Boards

extension OpenBoard {
    /// The sheet of paper on the desktop, without the strip for the buttons above it.
    var paperFrame: CGRect {
        CGRect(x: frame.maxX - paper.width, y: frame.maxY - BoardCard.strip - paper.height, width: paper.width, height: paper.height)
    }

    /// Whether a mark is on this board: at least half of it lies on the paper.
    func isUnder(_ mark: PointerMark) -> Bool { mark.frame.intersection(paperFrame).area >= mark.frame.area / 2 }

    /// What a mark goes around. Empty when that is nothing in particular, so that it means the whole board.
    func parts(in mark: PointerMark) -> [BoardPart] {
        let paper = paperFrame
        func isMeant(_ part: BoardPart) -> Bool {
            part.middles.contains { mark.covers(CGPoint(x: paper.minX + $0.x, y: paper.maxY - $0.y)) }
        }
        let (things, links) = (laidOut.parts.filter { !$0.isLink }, laidOut.parts.filter(\.isLink))
        let inside = things.filter(isMeant)
        guard inside.isEmpty else { return inside }
        // A loop around one word of a node, or around a piece of a tall matrix.
        let middle = CGPoint(x: mark.frame.midX - paper.minX, y: paper.maxY - mark.frame.midY)
        if let around = things.first(where: { $0.frame.contains(middle) }) { return [around] }
        return links.filter(isMeant)
    }
}

private extension BoardPart {
    var isLink: Bool { if case .link = kind { true } else { false } }
}
