import Foundation
import WispCanvas
import WispVisuals

/// What an answer puts on a board: which one a line goes on, when another one begins, and how large it is.
extension Drawings {
    /// A line for a board, with or without math. Text comes through `draw(_: MathCommand)`, because one board may not hold it.
    func drawOnBoard(_ piece: VisualPiece) {
        guard answer.isDrawing else { return }
        if piece == .draw(.clear) { return wipe() }
        answer.isAfterLine = true
        guard findPlace(for: piece) else { return answer.hasDrawn = true }
        let title = piece.newTitle
        if title != nil, answer.closed == .subject { answer.closed = nil }
        guard answer.closed != .subject else { return answer.hasDrawn = true }
        if let title, answer.board.isEmpty || answer.board.title != title || openBoard.map(mustStay) == true { start(title) }
        let known = answer.board
        (answer.repeated, answer.board) = answer.repeated.adding(piece, to: known)
        if title != nil, !answer.repeated.isRepeating { (answer.newBoards, answer.lostLines) = (answer.newBoards + 1, 0) }
        // One that was closed is still kept up to date, because the user may ask to see more of it.
        guard answer.closed == nil else { return answer.hasDrawn = true }
        guard answer.board.hasContent else { return }
        let wasOpen = openBoard != nil
        if !answer.repeated.isLookedFor || answer.board != known { brings(piece) }
        guard let id = answer.boardID, !answer.repeated.isRepeating else { return }
        drew(piece, on: id, wasOpen: wasOpen)
        if case .math(.matrix) = piece { answer.hasDrawn = true }  // the same one moves the plane once more
    }

    /// Whether another board with the title of this one goes beside it. A pinned board is never drawn over, and neither is a formula that
    /// was read before the one at hand. A held hint only adds to its board.
    private func mustStay(_ board: OpenBoard) -> Bool {
        guard !answer.repeated.isLookedFor else { return false }
        return board.isPinned || isAside(board) || (answer.isReading && answer.before?.contains { $0.id == board.id } == true)
    }

    /// Another board begins. The open one stays. This one goes beside it, or takes the place of the one that has its title.
    private func start(_ title: String) {
        guard answer.closed == nil else { return answer.closedID = nil }  // it is not the board any more that was closed
        settleBoard()
        let same = boards.last { $0.board.title == title && !mustStay($0) }
        (answer.board, answer.boardID) = (answer.repeated.isLookedFor ? same?.board ?? LiveVisual() : LiveVisual(), same?.id)
        answer.board = answer.board.after(answer.words)
        answer.linked = Linked(continues: same?.continues)
    }

    private func wipe() {
        // What belongs to words that are still to be said is not taken away before anybody has seen it.
        if aside?.keepsMarks != true { if isTold, !answer.queue.isEmpty { queue(.wipe) } else { removeMarks() } }
        boards = boards.filter { $0.isPinned || isAside($0) }
        boardsAreTold()
        (answer.board, answer.boardID, answer.hasUnsettledBoard, answer.textSince, answer.linked) = (LiveVisual(), nil, false, nil, Linked())
    }

    func settleBoard() {
        textEnds()
        guard answer.hasUnsettledBoard, answer.board.hasContent, let id = answer.boardID else { return }
        show(picture(on: id), isDone: true)
    }

    // MARK: - The open board

    var openBoard: OpenBoard? { answer.boardID.flatMap { id in boards.first { $0.id == id } } }
    /// The open board as it was before this answer.
    private var original: OpenBoard? { answer.before?.first { $0.id == answer.boardID } }
    /// How many lines of math the open board lost in this answer and before.
    var lostLines: Int { answer.lostLines + (answer.newBoards == 0 ? original?.lostLines ?? 0 : 0) }

    /// Lays the board out anew and puts it where it covers nothing that is being talked about. A board from before a held rung only gets
    /// longer, if there is room for that.
    func show(_ board: LiveVisual, isDone: Bool, isPinned: Bool = false, isBack: Bool = false) {
        let open = openBoard
        let placement = placement()
        guard let display = open.map({ placement.room(around: $0.frame) }) ?? placement.rooms.first else { return }
        let room = open?.room ?? BoardRoom(on: display.size, isGrowing: answer.isGrowing)
        let isWhole = (isDone || !answer.isRunning) && answer.linked.continues == nil  // the next sheet of a text has the room that the first one had
        let (sheet, paper) = BoardSizing.sheet(of: board, in: room.fitted(to: display.size), from: open?.paper, isDone: isDone || isTold, isWhole: isWhole)
        let size = BoardCard.size(for: paper)
        if let open {
            let frame = placement.resized(open.frame, to: size, isHandPlaced: open.isHandPlaced || open.isPinned)
            let isWatched = answer.shownSince[open.id] != nil
            let longer = isWatched || answer.kept.contains(open.id) ? open.continued(with: board, as: sheet, in: display, isWatched: isWatched) : nil
            let anew = open.showing(board, sheet.replaying(like: open.laidOut), paper: paper, in: frame)
            let changed = (longer ?? (isWatched ? grown(open, with: board) : nil) ?? anew).missing(lostLines).seeing(seen(on: open.id))
            replace(changed)
            keep(changed)
        } else if let frame = opening(for: size, upTo: BoardCard.size(for: room.reserve(for: board, whole: isWhole ? paper : nil))) {
            // One from the shelf keeps its id, and so does one that had to make room while it was drawn.
            let new = OpenBoard(
                id: answer.boardID ?? UUID(), board: board, laidOut: sheet, paper: paper, room: room, frame: frame, isPinned: isPinned,
                lostLines: lostLines, continues: answer.linked.continues, seen: answer.boardID.flatMap(seen)
            )
            answer.boardID = new.id
            if !answer.begun.contains(new.id) { answer.begun += [new.id] }
            boards = inOrder(boards, with: new)
            keep(new)
        }
        (answer.hasDrawn, answer.hasUnsettledBoard, answer.drawnID) = (true, !isDone, answer.boardID)
        if let id = answer.boardID { present(id, after: open, isBack: isBack) }
    }
}
