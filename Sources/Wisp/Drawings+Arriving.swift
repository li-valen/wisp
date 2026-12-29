import Foundation
import WispCanvas
import WispVisuals

/// Boards come with the voice, as marks do. Each opens with the first words that were written after it, laid out from all that is here by then, and every
/// node, bar and line of math on it comes with its own sentence. So nothing that somebody looks at has to move because of a line that comes later.
///
/// The first thing that an answer shows opens sooner, as soon as nothing about its size can change: once all of the answer is here, or, for a picture with
/// numbers, once its first words are. A text is there to be read, so it waits for nothing. Without anybody who talks along, nothing does.
extension Drawings {
    /// So long the voice goes on without a flow or lines of math of which not all is here yet, in seconds. After that, what still comes finds a place
    /// around the rest.
    private static let patience: TimeInterval = 0.6

    /// How far the voice is, in Claude's own words. Nil once everything was said.
    private var heardOfClaude: Int? { heard.map { answer.queue.claudes($0) } }

    /// Whether the board at hand waits for its words. One that is read off the screen is to be copied as soon as the answer is here.
    private var isToldBoard: Bool { isTold && !answer.isReading && answer.board.page == nil }

    /// A line has changed the board at hand. It is shown, or kept until its words come.
    func brings(_ piece: VisualPiece?) {
        guard isToldBoard else {
            showsNow()
            return show(answer.board, isDone: false)
        }
        answer.isReplyOver = false
        let id = answer.boardID ?? UUID(), isOpen = boards.contains { $0.id == id }
        answer.boardID = id
        if !answer.begun.contains(id) { answer.begun += [id] }
        if answer.board.stage != nil { notesPicture(on: id, isAfterWords: piece == nil) } else if let piece { notes(piece, on: id, isNew: !isOpen) }
        answer.hasDrawn = true
        if answer.shownSince[id] != nil { return showPicture(on: id) }
        let coming = ComingBoard(
            id: id, board: answer.board, continues: answer.linked.continues, lostLines: answer.lostLines, isNew: !isOpen,
            place: answer.coming.first { $0.id == id }?.place ?? answer.board.said.letters
        )
        answer.coming = answer.coming.contains { $0.id == id } ? answer.coming.map { $0.id == id ? coming : $0 } : answer.coming + [coming]
        tellBoards()
    }

    private func notes(_ piece: VisualPiece, on id: OpenBoard.ID, isNew: Bool) {
        let isMoving = if case .math(.matrix) = piece { true } else if case .math(.vector) = piece { answer.board.math.plane.matrix != nil } else { false }
        var telling = answer.told[id] ?? BoardTelling(after: boards.first { $0.id == id }?.board.sheet ?? LiveBoard(), isNew: isNew)
        telling.adds(answer.board.sheet, at: answer.board.said.letters, isMoving: isMoving)
        answer.told[id] = telling
    }

    /// A round of a picture is whole, so all of its names have their places.
    private func notesPicture(on id: OpenBoard.ID, isAfterWords: Bool) {
        guard answer.board.stage?.isComplete == true else { return }
        let place = isAfterWords ? answer.lastWords : answer.board.said.letters
        answer.rounds[id] = (answer.rounds[id] ?? []).filter { $0.place != place } + [PictureRound(place: place, board: answer.board)]
    }

    /// A picture that stands still grows with the voice as well: each curve comes with its sentence, and what is there stays where it is. One that moves
    /// is there as a whole, because every step has to know where all of it is in the end.
    func picture(on id: OpenBoard.ID) -> LiveVisual {
        let rounds = answer.rounds[id] ?? [], all = id == answer.boardID ? answer.board : rounds.last?.board ?? answer.board
        guard let heard = heardOfClaude, let first = rounds.first, let stage = all.stage, stage.steps.isEmpty, stage.mark != .play else { return all }
        return rounds.last { $0.place <= max(heard, first.place) }?.board ?? all
    }

    /// Does this as if the answer had written on that board last.
    private func writing(on id: OpenBoard.ID, _ board: LiveVisual, continues: OpenBoard.ID? = nil, lostLines: Int = 0, _ act: () -> Void) {
        guard id != answer.boardID else { return act() }
        let hand = (board: answer.board, id: answer.boardID, continues: answer.linked.continues, lost: answer.lostLines, drawn: answer.drawnID)
        (answer.board, answer.boardID, answer.linked.continues, answer.lostLines) = (board, id, continues, lostLines)
        act()
        (answer.board, answer.boardID, answer.linked.continues, answer.lostLines, answer.hasUnsettledBoard) = (hand.board, hand.id, hand.continues, hand.lost, false)
        answer.drawnID = hand.drawn ?? answer.drawnID  // what was written on last
    }

    private func showPicture(on id: OpenBoard.ID) {
        let picture = picture(on: id), isAtHand = id == answer.boardID
        guard let open = boards.first(where: { $0.id == id }), !open.board.isLike(picture) else { return }  // or somebody has closed it
        writing(on: id, picture) { show(picture, isDone: !isAtHand) }
    }

    /// Call it before these words count.
    func wordsCome(_ words: String) {
        if answer.isAfterLine, words.letterCount > 0 { (answer.lastWords, answer.isAfterLine) = (answer.board.said.letters, false) }
    }

    /// No more words come, so whatever was drawn after the last ones belongs to these.
    func boardsEnd() {
        guard answer.isAfterLine else { return }
        let place = answer.board.said.letters, start = answer.lastWords
        answer.told = answer.told.mapValues { telling in
            var telling = telling
            telling.ends(at: place, lastWordsFrom: start)
            return telling
        }
        answer.isAfterLine = false
        answer.coming = answer.coming.map { $0.place == place ? $0.at(start) : $0 }
    }

    /// Another reply may follow, but not on what is here now.
    func replyEnds() {
        textEnds()
        boardsEnd()
        answer.isReplyOver = true
        tellBoards()
    }

    // MARK: - With the voice

    /// Shows what is due. Call it when the voice has moved on, and when more of the answer is here.
    func tellBoards() {
        guard isTold, !isPaused, !(answer.coming.isEmpty && answer.told.isEmpty && answer.rounds.isEmpty) else { return }
        let heard = heardOfClaude ?? .max
        while let next = answer.coming.first {
            if next.place <= heard, answer.dueSince == nil { awaits(next) }
            guard isDue(next) else { break }
            opens(next)
        }
        for id in answer.rounds.keys where answer.shownSince[id] != nil { showPicture(on: id) }
        let shown = boards.map { answer.shownSince[$0.id] == nil ? $0 : $0.seeing(seen(on: $0.id)) }
        if shown != boards { boards = shown }
        for (id, telling) in answer.told {
            guard let since = answer.shownSince[id], telling.moves(after: answer.toldUpTo[id] ?? -1, upTo: heard) else { continue }
            movePlane(id, isNew: now().timeIntervalSince(since) < Self.firstLook, isAgain: telling.isAgain(after: answer.toldUpTo[id] ?? -1))
        }
        answer.toldUpTo = answer.told.mapValues { _ in heard }.filter { answer.shownSince[$0.key] != nil }
        if heardOfClaude == nil, !answer.isRunning { (answer.told, answer.rounds) = ([:], [:]) }
        letGoOfPictures()
    }

    /// The finished plane is seen for at least so long before it moves.
    private static let firstLook: TimeInterval = 0.5

    /// What can be seen of a board now, or nil for all of it.
    func seen(on id: OpenBoard.ID) -> LiveBoard? {
        guard let telling = answer.told[id], let heard = heardOfClaude, !telling.isWhole(at: heard) else { return nil }
        return telling.seen(at: heard)
    }

    /// Its words have come, and in a moment it is there, also if the voice says nothing more until then.
    private func awaits(_ next: ComingBoard) {
        answer.dueSince = now()
        guard !next.board.needsAllOfIt else { return }
        willShow()
        Task { [weak self] in
            // Nothing cancels this. By then it may be open, or never come.
            do { try await Task.sleep(for: .seconds(Self.patience + 0.02)) } catch { return }
            self?.tellBoards()
        }
    }

    /// Whether a board comes in a moment, with the words that are being said now.
    var hasDueBoard: Bool { answer.dueSince != nil && answer.coming.first?.board.needsAllOfIt == false }

    private func isDue(_ coming: ComingBoard) -> Bool {
        guard coming.board.hasContent else { return false }
        let isWhole = !answer.isRunning || answer.isReplyOver || coming.id != answer.boardID
        // Nobody talks along for a guest, so it opens once, with all of it.
        guard let heard = heardOfClaude else { return aside == nil || isWhole }
        guard coming.place <= heard else { return coming.isNew && isFirstToSee && !hasNewCaption() && (isWhole || coming.board.stage?.isComplete == true) }
        if isWhole || coming.board.stage != nil { return true }
        guard !coming.board.needsAllOfIt, let since = answer.dueSince else { return false }
        return now().timeIntervalSince(since) >= Self.patience
    }

    /// Nothing of this answer was marked, pointed at or drawn on a board before.
    private var isFirstToSee: Bool { answer.shownSince.isEmpty && answer.layers.isEmpty && !answer.hasPointed }
    /// Whether the first thing to see is a board that opens as soon as all of it is here.
    var bringsBoardSoon: Bool { answer.coming.first?.isNew == true && isFirstToSee }

    private func opens(_ coming: ComingBoard) {
        answer.coming = answer.coming.filter { $0.id != coming.id }
        answer.dueSince = nil
        guard coming.isNew || boards.contains(where: { $0.id == coming.id }) else { return }  // somebody has closed it meanwhile
        showsNow()
        let hand = answer.boardID
        writing(on: coming.id, coming.board, continues: coming.continues, lostLines: coming.lostLines) {
            show(picture(on: coming.id), isDone: !answer.isRunning || answer.isReplyOver || coming.id != hand)
        }
        answer.shownSince[coming.id] = now()
        look(at: coming.id)
        if !answer.isRunning { boards = boards.map { $0.id == coming.id && $0.canMove ? $0.saying(answer.words) : $0 } }
    }

    /// Boards stand in the order in which they were begun, also if one had to wait for its words and a text beside it did not.
    func inOrder(_ boards: [OpenBoard], with new: OpenBoard) -> [OpenBoard] {
        let later = answer.begun.drop { $0 != new.id }.dropFirst()
        let place = boards.firstIndex { later.contains($0.id) } ?? boards.endIndex
        return boards[..<place] + [new] + boards[place...]
    }

    /// A board that fills has no room any more where it stands. It moves as a whole then, and nothing on it does.
    func grown(_ open: OpenBoard, with board: LiveVisual) -> OpenBoard? {
        guard let sheet = open.laidOut.extended(with: board, upTo: open.room.most) else { return nil }
        let paper = CGSize(width: max(open.paper.width, sheet.size.width), height: max(open.paper.height, open.room.height(sheet.size.height, for: board)))
        let frame = placement(for: open.id).resized(open.frame, to: BoardCard.size(for: paper), isHandPlaced: open.isHandPlaced || open.isPinned)
        return open.showing(board, sheet, paper: paper, in: frame)
    }

    /// The answer is over, or was stopped. What somebody has seen a part of is there as a whole, and what nobody has seen yet never was there.
    func boardsAreTold() {
        let pictures = answer.rounds.keys.filter { answer.shownSince[$0] != nil }, wasDone = isVoiceDone
        isVoiceDone = true  // then all of a picture counts as told
        pictures.forEach(showPicture)
        isVoiceDone = wasDone
        (answer.coming, answer.told, answer.rounds) = ([], [:], [:])
        if boards.contains(where: { $0.seen != nil }) { boards = boards.map { $0.seeing(nil) } }
    }

    /// The rest of the lines for a board that is open goes on it at once, or there would be a hole in it. What was begun and never seen is no board that
    /// anybody could want more of.
    func forgetsComing() {
        while let next = answer.coming.first(where: { !$0.isNew || answer.isGrowing }) { opens(next) }  // the next hint goes on where this one ends
        guard answer.coming.contains(where: { $0.id == answer.boardID }) else { return }
        let open = boards.first { $0.id == answer.boardID }
        (answer.board, answer.boardID) = (open?.board ?? LiveVisual(), open?.id)
    }

    /// Opens what still waits, because somebody needs it now.
    func bringsAll() {
        textEnds()
        while let next = answer.coming.first { opens(next) }
    }
}

private extension LiveVisual {
    /// Whether another thing on it changes the size or the place of all others. It opens with the last line of the answer at the latest.
    var needsAllOfIt: Bool {
        guard stage == nil, !hasMath else { return false }
        switch ink.kind {
        case .timeline, .cycle, .compare, .chart: return true
        case .flow, .tree: return false
        }
    }
}
