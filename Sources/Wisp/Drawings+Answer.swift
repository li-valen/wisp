import Foundation
import WispCanvas
import WispVisuals

/// What `Drawings` remembers while an answer arrives.
extension Drawings {
    enum Layout {
        /// How long marks stay after the voice is done.
        static let linger: Duration = .seconds(20)
        /// The dark around a spotlight does not, because whoever wants to go on needs the whole screen.
        static let afterglow: Duration = .seconds(1.5)
        /// How much longer the marks of a proof check stay. Wisp cannot see what is typed, and that moves what they mark, too.
        static let thinkingTime: Duration = .seconds(280)
        /// So many always stay open. Beyond that the oldest one goes when no display has a free place for a new one.
        static let boardsThatStay = 3
        /// What the user asks about is around the pointer.
        static let pointerArea = CGSize(width: 140, height: 100)
        /// The companion and its aura beside the thing it points at.
        static let pointArea = CGSize(width: 106, height: 106)
    }

    /// What the user closed while the answer was on its way.
    enum Closed {
        /// The board that the question seemed to be about. Lines that change it go nowhere, but the answer can start another one.
        case subject
        /// A board of this answer, so the rest of the answer must not bring it back.
        case own
    }

    /// The answer that is arriving, or the last one.
    struct Answer {
        let id = UUID()
        var splitter = AnswerSplitter()
        /// What of it waits for the voice.
        var queue = PenQueue()
        /// What the voice was given before this answer.
        var voiceStart = 0
        /// What is known of its pictures.
        var reading = Reading(start: .distantPast)
        /// False when the user turned drawing off, and once the answer was stopped.
        var isDrawing = false
        /// It shows a step of a guide, so its ring stays until that is done, see Drawings+Guide.swift.
        var isStep = false
        /// Whether its marks stay while the person thinks.
        var marksStay = false
        /// The app in front when it began, or nil while that is not known.
        var app: pid_t?
        /// What the marks are measured in. Dropped as soon as the answer is complete.
        var pictures: [CapturedScreen] = []
        /// Claude sees another window by now than the person, so nothing new is marked or pointed at.
        var isBlind = false
        var pointer = CGPoint.zero
        var pointedAt: [CGRect] = []
        /// Where the companion rests beside the last mark, with its label.
        var rest: CGRect?
        var board = LiveVisual()
        /// All that it has said so far. A step of a stage waits for the words before it.
        var words = ""
        /// The open board that this answer draws on, or would change.
        var boardID: OpenBoard.ID?
        /// The board that it drew on last.
        var drawnID: OpenBoard.ID?
        /// The boards that belong to that one, see Drawings+Text.swift.
        var linked = Linked()
        /// That board if the user closed it. `board` still has all that it held, and gets the rest of the answer.
        var closedID: OpenBoard.ID?
        var closed: Closed?
        /// All boards as they were before this answer, for when it is taken back. Nil when there is no answer.
        var before: [OpenBoard]?
        /// Those of them that nobody could clear with drawing off, so they go when the answer begins.
        var unrelated: Set<OpenBoard.ID> = []
        /// The boards that the pointer was on when the question began.
        var underPointer: Set<OpenBoard.ID> = []
        /// More will be added later to what this answer draws, so its boards leave room for that.
        var isGrowing = false
        /// It reads something off a screen, so its board never takes the place of one that was read before.
        var isReading = false
        /// The boards that were there before a held rung goes on, and what it repeats of them.
        var kept: Set<OpenBoard.ID> = []
        var repeated = RepeatedLines(isLookedFor: false)
        /// The boards that wait for their words, in the order they are to open, and since when the first of them could, see Drawings+Arriving.swift.
        var coming: [ComingBoard] = [], dueSince: Date?
        /// What of its boards comes with which words, and how far the voice was when that was looked at last.
        var told: [OpenBoard.ID: BoardTelling] = [:], toldUpTo: [OpenBoard.ID: Int] = [:]
        /// How its pictures with numbers grow with the voice.
        var rounds: [OpenBoard.ID: [PictureRound]] = [:]
        /// Those that it wrote on, in the order of their first lines.
        var begun: [OpenBoard.ID] = []
        /// Since when each board can be seen as this answer has it.
        var shownSince: [OpenBoard.ID: Date] = [:]
        /// A line for a board came after the last words, and where those began that came after the line before.
        var isAfterLine = false, lastWords = 0
        /// Since when a text waits for the rest of it, see Drawings+Text.swift.
        var textSince: Date?
        /// All lines of this reply are here.
        var isReplyOver = false
        /// What it drew or changed, as it is now, also if that has left the screen.
        var changed: [OpenBoard] = []
        var isRunning = false
        /// Words came after the last line that was drawn, so what is on the board is all of it.
        var hasGoneOn = false
        var hasPointed = false, hasDrawn = false, hasUnsettledBoard = false
        /// The layers of its marks, also of those that are kept by now.
        var layers: Set<UUID> = []
        /// The ember points at something for it right now, and when it is there.
        var isPointing = false, arrival = Date.distantPast
        /// It was told before and comes once more, and whether it is still looked up where its things are now, see Drawings+Again.swift.
        var isAgain = false, isSearching = false
        /// What the companion has set out for before that was certain, see Drawings+Ahead.swift.
        var ahead: PenQueue.Job.Kind?
        /// That is in no queue yet, because what Claude has written so far may be an excuse.
        var isAheadHeld = false
        /// How many boards it started, and how many lines of math the last one lost.
        var newBoards = 0, lostLines = 0

        /// What `resume(isDrawing:)` needs to go on with it.
        var stopped: Answer {
            Answer(isStep: isStep, board: board, boardID: boardID, drawnID: drawnID, linked: linked, closedID: closedID, hasDrawn: hasDrawn, lostLines: lostLines)
        }
    }
}

// MARK: - After an answer

extension Drawings {
    /// Goes on with the answer that was stopped, on the board that it drew on. What is there keeps its place wherever that is
    /// possible. A board of this answer that was closed opens again with all that it held, because somebody asked to see more of it.
    /// Nothing is marked or pointed at any more: the screen may have changed since the pictures.
    func resume(isDrawing: Bool) {
        hiding?.cancel()
        lookAway()
        bringsAll()  // the voice may still be at the words before, and what they are about is not to be lost
        boardsAreTold()
        (screens, onPoint, onMark, onDraw, onSetOut, isVoiceDone, isPaused) = ([], nil, nil, nil, nil, false, false)
        let last = answer
        let id = last.boardID ?? last.closedID
        let open = boards.first { $0.id == id }
        // The question was about a board that is gone now, and the answer never drew on it.
        let isGone = open == nil && last.boardID != nil && last.boardID != last.drawnID
        let board = (last.closedID == nil ? open?.board : nil) ?? (isGone ? LiveVisual() : last.board)
        answer = Answer(
            isDrawing: isDrawing, pointer: pointer(), board: board.expectingAnswer(), boardID: isGone ? nil : id, drawnID: last.drawnID, linked: last.linked,
            before: boards, isGrowing: true, kept: Set(boards.map(\.id)), repeated: RepeatedLines(isLookedFor: true), isRunning: true,
            lostLines: open == nil ? last.lostLines : 0
        )
        answer.voiceStart = given?() ?? 0
        motion.answerBegins()
        toldBegins(marksStay: false)
        toldBefore = nil
    }

    /// The answer was taken back, and with it everything it drew, cleared or moved.
    func withdraw() {
        let isUnanswered = earlier != nil
        boardsAreTold()
        if let before = answer.before { boards = before }
        showStagesAgain()
        // The shelf only has to hear of a pin that one of these got meanwhile.
        let restored = boards.filter { board in answer.changed.contains { $0.id == board.id } }
        (answer.hasUnsettledBoard, answer.textSince, answer.changed, answer.isRunning) = (false, nil, restored, false)
        stop()
        keeper.forget()
        that.rewritten = nil
        if !isUnanswered { answer = Answer() }  // nobody can ask for more of it
    }

    /// Closes everything but pinned boards, which the person keeps whatever becomes of the conversation.
    func forget() {
        (answer.hasUnsettledBoard, answer.textSince, answer.changed) = (false, nil, [])
        stop()
        lookAway()
        handover.forget()
        keeper.forget()
        // A text is one thing, whichever of its sheets was pinned.
        let pinned = boards.filter { ContinuedText.sheets(of: $0, among: boards).contains(where: \.isPinned) }
        (screens, boards, answer, that, told) = ([], pinned.map { $0.saying("") }, Answer(), WhatIsMeant(), ToldAnswer())
    }
}

extension VisualPiece {
    /// Whether it is said and not drawn. Nil for nothing but blanks.
    var isWords: Bool? {
        guard case let .speech(text) = self else { return false }
        return text.allSatisfy(\.isWhitespace) ? nil : true
    }

    /// The title of the board that this line starts, or nil for any other line.
    var newTitle: String? {
        switch self {
        case let .draw(.board(_, title)), let .math(.board(_, title)): return title
        case let .stage(.board(_, title, _, _, _)): return title
        case .speech, .draw, .math, .stage, .note, .unread: return nil
        }
    }
}
