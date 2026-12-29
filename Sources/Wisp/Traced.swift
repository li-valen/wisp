import CoreGraphics
import WispCanvas
import WispCore

/// What the person marked during one question. Kept in memory until the answer is over.
struct Traced: Sendable {
    struct Item: Sendable {
        let mark: PointerMark
        /// The open boards that it is on or goes around, the topmost last. None for a place on the screen.
        let boards: [OpenBoard]
    }

    static let nothing = Traced([], on: [])

    /// In the order they were made. The first one is mark 1.
    let items: [Item]
    /// Sent after the pictures of the screens, never among them: those are numbered.
    var closeUps: [ScreenImage] = []
    /// The one part that was clicked and not circled, see BoardPartClick.swift.
    private(set) var clicked: BoardPart?

    /// `boards` are the open ones, the topmost last.
    init(_ marks: [PointerMark], on boards: [OpenBoard]) {
        items = marks.map { Item(mark: $0, boards: boards.marked(by: $0)) }
    }

    /// A click on something on a board. It counts as a loop right around it.
    init(_ part: BoardPart, on board: OpenBoard) {
        let (paper, spot) = (board.paperFrame, part.outline)
        let area = CGRect(x: paper.minX + spot.minX, y: paper.maxY - spot.maxY, width: spot.width, height: spot.height)
        let corners = [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY), CGPoint(x: area.minX, y: area.maxY)]
        items = [Item(mark: .loop(corners), boards: [board])]
        clicked = part
    }

    /// Every board that was circled, once. The last one is what the question is about.
    var boards: [OpenBoard] {
        items.flatMap(\.boards).reduce([]) { earlier, board in earlier.filter { $0.id != board.id } + [board] }
    }

    /// What was marked on this board. Empty when that is all of it, or nothing in particular.
    func parts(on board: OpenBoard?) -> [BoardPart] {
        guard let board else { return [] }
        if let clicked { return [clicked] }
        let marks = items.filter { $0.boards.last?.id == board.id }
        guard !marks.contains(where: { $0.boards.count > 1 || board.isWhole(in: $0.mark) }) else { return [] }
        return marks.flatMap { board.parts(in: $0.mark) }.reduce([]) { $0.contains($1) ? $0 : $0 + [$1] }
    }

    /// Something on a screen was marked, and no board.
    var isOnScreen: Bool { !items.isEmpty && boards.isEmpty }

    /// The other circled boards as text, because pictures do not show them. Claude gets the last one anyway, to change it.
    var reading: String? {
        let others = boards.dropLast().map { TraceNote.reading($0.board) }
        return others.isEmpty ? nil : others.joined(separator: "\n\n")
    }

    /// The marks that are places on a screen, by their number.
    var places: [(number: Int, area: CGRect)] {
        items.enumerated().filter { $0.element.boards.isEmpty }.map { ($0.offset + 1, $0.element.mark.frame) }
    }

    func note(on screens: [CapturedScreen]) -> String? {
        if let clicked, let board = boards.last {
            return PartQuestion.note(for: TraceNote.words(for: .board(title: board.board.title, parts: [clicked])))
        }
        let places = items.enumerated().compactMap { index, item in
            (Self.place(of: item) ?? Self.place(of: item.mark, on: screens)).map { (index + 1, $0) }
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

    /// Nil when it is on no board.
    private static func place(of item: Item) -> TraceNote.Place? {
        guard let board = item.boards.last else { return nil }
        guard item.boards.count == 1 else { return .boards(titles: item.boards.map(\.board.title)) }
        return .board(
            title: board.board.title, parts: board.isWhole(in: item.mark) ? [] : board.parts(in: item.mark), area: board.area(of: item.mark)
        )
    }
}

// MARK: - Boards

private extension [OpenBoard] {
    /// The boards that a mark means, out of all open ones with the topmost last. A loop around boards means them, and one that is
    /// mostly on a board means something there.
    func marked(by mark: PointerMark) -> [OpenBoard] {
        /// Boards that fill less of a loop than this only happen to lie on what it is around.
        let leastShare: CGFloat = 0.2
        let taken = enumerated().filter { index, board in
            let paper = board.paperFrame
            func isHalfIn(_ area: CGRect) -> Bool { area.intersection(paper).area >= paper.area / 2 }
            return isHalfIn(mark.frame) && !dropFirst(index + 1).contains { isHalfIn($0.paperFrame) }
        }.map(\.element)
        if !taken.isEmpty, taken.reduce(0, { $0 + $1.paperFrame.area }) >= mark.frame.area * leastShare { return taken }
        return last { mark.frame.intersection($0.paperFrame).area >= mark.frame.area / 2 }.map { [$0] } ?? []
    }
}

extension OpenBoard {
    /// How far below something a line can be and still underline it, in points. Lines of math are not much farther apart. A loop
    /// that is higher than this underlines nothing.
    private static let underlining: CGFloat = 22

    /// The sheet of paper on the desktop, without the strip for the buttons above it.
    var paperFrame: CGRect {
        CGRect(x: frame.maxX - paper.width, y: frame.maxY - BoardCard.strip - paper.height, width: paper.width, height: paper.height)
    }

    /// What a mark goes around or underlines. Empty when that is nothing in particular, so that it means the whole board.
    func parts(in mark: PointerMark) -> [BoardPart] {
        let paper = paperFrame
        func isMeant(_ part: BoardPart) -> Bool {
            part.middles.contains { mark.covers(CGPoint(x: paper.minX + $0.x, y: paper.maxY - $0.y)) }
        }
        let inside = things.filter(isMeant)
        guard inside.isEmpty else { return inside }
        // A loop around one word of a node, or around a piece of a tall matrix.
        let middle = CGPoint(x: mark.frame.midX - paper.minX, y: paper.maxY - mark.frame.midY)
        if let around = things.first(where: { $0.frame.contains(middle) }) { return [around] }
        let links = shown.parts.filter { $0.isLink && isMeant($0) }
        return links.isEmpty ? thing(above: mark).map { [$0] } ?? [] : links
    }

    /// Which piece of a stage a mark is on, in the numbers of the stage. A curve is long, and its name does not say that.
    func area(of mark: PointerMark) -> String? {
        guard let scene = laidOut.scene, !isWhole(in: mark) else { return nil }
        let paper = paperFrame
        let area = CGRect(x: mark.frame.minX - paper.minX, y: paper.maxY - mark.frame.maxY, width: mark.frame.width, height: mark.frame.height)
        return scene.words(forArea: area)
    }

    /// Whether a mark goes around the whole sheet, or around everything there is on it.
    func isWhole(in mark: PointerMark) -> Bool {
        mark.frame.contains(paperFrame) || (things.count > 1 && parts(in: mark) == things)
    }

    private var things: [BoardPart] { shown.parts.filter { !$0.isLink } }

    /// What a mark in the empty room below something underlines. Scrubs seldom touch the words, and a flat loop is a scrub that
    /// was not repeated.
    private func thing(above mark: PointerMark) -> BoardPart? {
        guard mark.shape == .line || mark.frame.height <= Self.underlining else { return nil }
        let paper = paperFrame
        let line = paper.maxY - (mark.shape == .line ? mark.line.first?.y ?? mark.frame.midY : mark.frame.midY)
        let (left, right) = (mark.frame.minX - paper.minX, mark.frame.maxX - paper.minX)
        func isAlong(_ part: CGRect) -> Bool { min(right, part.maxX) - max(left, part.minX) >= min(right - left, part.width) / 2 }
        return things.filter { $0.frame.minY <= line && line - $0.frame.maxY <= Self.underlining && isAlong($0.frame) }
            .max { $0.frame.maxY < $1.frame.maxY }
    }
}
