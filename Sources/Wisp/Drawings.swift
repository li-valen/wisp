import AppKit
import LiveWatchCore
import WispCanvas
import WispCore

/// Draws while Wisp talks. It takes the draw lines out of an answer as it streams in, hands back the words, and keeps the marks
/// and boards that are on the screens. `DrawingWindows` shows them.
///
/// Marks belong to the picture they were measured in, so they go soon after the voice. Boards stay while the conversation is
/// about the same thing: a new one opens beside them. Claude, who knows what the question is about, clears them when it has
/// moved on. A pinned board stays until it is closed.
@MainActor
final class Drawings: ObservableObject {
    /// Said for an answer that only draws. Nothing of a draw line is ever spoken, its labels included.
    static let wordsForSilence = "Here, take a look."

    // These are set only here and in extensions of this class, and so is `answer`.
    @Published var screens: [DrawnScreen] = [] {
        didSet { if oldValue.hasMarks, !screens.hasMarks { keeper.gone() } }
    }
    /// Whether Escape removes marks that stay. A while after the voice the app in front gets its key back, and the marks stay on.
    @Published var marksTakeEscape = false
    @Published var boards: [OpenBoard] = [] {
        didSet {
            let gone = oldValue.map(\.id).filter { id in !boards.contains { $0.id == id } }
            if !gone.isEmpty { closedIDs = closedIDs.filter { !gone.contains($0) } + gone }
        }
    }
    /// The boards that left the screen, whoever closed them, the last one at the end. Some may be open again.
    private(set) var closedIDs: [OpenBoard.ID] = []

    /// Sends the companion to a spot that the answer talks about.
    var onPoint: ((PointTarget) -> Void)?
    /// Called with the middle of every mark, on the desktop.
    var onMark: ((CGPoint) -> Void)?
    /// Wisp's own panel while it is open, which a board should not cover.
    var panelFrame: () -> CGRect? = { nil }
    /// Whether the companion is hidden, so that places are marked, see Drawings+Hidden.swift.
    var marksPlaces = false
    /// The frame around a board that is pointed out while it is hidden. It is no mark: nobody keeps it, and Claude knows nothing of it.
    @Published var outline: DrawnScreen?
    /// The parts of screens that Claude can name in the reply that is arriving, by number. None as long as it only gets whole screens.
    var parts: () -> [Int: PartOrigin] = { [:] }
    /// Whether that panel takes the typing. Then Escape is meant for it and closes no board.
    @Published var isPanelTyping = false
    /// Whether Wisp uses the mouse and the keys itself. Boards then let clicks through, and Escape is left alone.
    @Published var isActing = false
    /// Whether a step may be using the real mouse and keyboard right now. Then everything of Wisp's lets clicks through.
    @Published var isLending = false
    /// Where the other windows of Wisp's are, see Drawings+Windows.swift.
    @Published var ownWindows: [OwnWindow: CGRect] = [:]
    /// Whether Wisp talks, or writes because nobody can hear it. Escape then silences it.
    @Published var isTalking = false
    /// Silences it, and returns false if there was nothing more to silence.
    var onSilence: () -> Bool = { false }
    /// Called with the boards that an answer drew or changed, once it is over, and with one that was pinned or unpinned.
    var onKeep: (([OpenBoard]) -> Void)?
    /// Copies or saves a board, and returns what went wrong.
    var onExport: ((OpenBoard, BoardExport.Way) async -> String?)?
    /// Closes the shelf if it is open, because Escape is for whatever is in front.
    var closesShelf: () -> Bool = { false }
    /// The plane that "again" means now, see PlayAgain.swift. Nothing else sets it.
    var shownPlane: OpenBoard.ID?
    /// How long marks stay is counted on this one.
    var clock: any Clock<Duration> = ContinuousClock()
    var frontApp: () -> pid_t? = { FrontApp.process() }

    /// What a board can have of the display with the pointer.
    var room: CGSize { placement(for: nil, at: pointer()).rooms.first?.size ?? BoardSizing.laptop }
    var hasPointed: Bool { answer.hasPointed }
    var hasDrawn: Bool { answer.hasDrawn }
    /// The board that this answer started last, unless the user closed it. One with the title of an open board has its id.
    var newBoard: OpenBoard? { answer.newBoards > 0 || !(answer.before ?? []).contains { $0.id == answer.boardID } ? openBoard : nil }
    var hasSeveralNewBoards: Bool { answer.newBoards > 1 }
    /// The board that the last answer drew is not open any more.
    var hasLostBoard: Bool { lastAnswer.drawnID.map { id in !boards.contains { $0.id == id } } ?? false }

    /// What was shown can be handed over. Its slip comes and goes with the marks.
    var handover: Handover { aside?.handover ?? ownHandover }
    let ownHandover = Handover()
    /// Marks that stay, and what becomes of all others.
    let keeper = MarkKeeper()
    /// While a guest is answered, see Drawings+Guest.swift.
    var aside: Aside?
    /// The boards that guests have drawn since the person's last answer, and whether the marks are for one.
    var guestBoards: Set<OpenBoard.ID> = [], areMarksOfGuest = false
    /// Everything that was ever drawn for one. A guest's belongs to the person after a while, but nothing on it was shown because they had asked.
    var drawnForGuests: Set<OpenBoard.ID> = []
    let displays: @MainActor () -> [Display]
    let pointer: () -> CGPoint
    var answer = Answer()
    /// The answer before, until something of the new one is here. A question that comes to nothing leaves it as it was.
    var earlier: Answer?
    /// See Drawings+That.swift.
    var that = WhatIsMeant()
    /// The words that are known now only took a single mark away.
    var hasErasedOne = false
    /// Removes the marks after a while.
    var hiding: Task<Void, Never>?

    init(
        displays: @escaping @MainActor () -> [Display] = { Display.all() },
        pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation }
    ) {
        self.displays = displays
        self.pointer = pointer
    }

    // MARK: - One answer

    /// Starts the answer to a question about these pictures. Returns the board that the question is most likely about as text,
    /// and the names of the others, so that Claude can change it, add another one, or clear them. With drawing off nobody could
    /// clear a board, so once the answer begins only those stay that are pinned, that were `circled` while asking or that the question
    /// is about. The last one that was circled is what it is about.
    /// - Parameters:
    ///   - marksStay: Whether the marks stay while the person thinks, see `hasLastingMarks`.
    ///   - isGrowing: Whether more may be added to the answer later, see `resume(isDrawing:)`.
    ///   - isReading: Whether it reads something off a screen. What was read before stays then, whatever its title is.
    func begin(
        question: String, on pictures: [CapturedScreen], isDrawing: Bool, circled: [OpenBoard.ID] = [], marksStay: Bool = false,
        isGrowing: Bool = false, isReading: Bool = false
    ) -> String? {
        hiding?.cancel()
        earlier = earlier ?? answer
        lookAway()
        // A guest is told of no board, and all of them stay. Nobody thinks for minutes about marks that they have not asked for.
        let marksStay = marksStay && aside == nil
        let about = aside == nil ? subject(of: question, isDrawing: isDrawing, circled: circled) : Subject(staying: boards)
        let (subject, staying, pointer) = (about.board, about.staying, pointer()), keepsMarks = keepsMarksAside()
        if !keepsMarks { screens = Self.screens(for: pictures) }
        answer = Answer(
            isDrawing: isDrawing, marksStay: marksStay || keepsMarks, app: keepsMarks ? answer.app : marksStay ? frontApp() : nil, pictures: pictures, pointer: pointer,
            board: subject?.board ?? LiveBoard(), boardID: subject?.id, before: boards, unrelated: Set(boards.map(\.id)).subtracting(staying.map(\.id)),
            underPointer: Set(staying.filter { $0.frame.contains(pointer) }.map(\.id)), isGrowing: isGrowing, isReading: isReading, isRunning: true
        )
        if !keepsMarks { marksTakeEscape = marksStay }
        keeper.begins(with: pictures)
        if isDrawing || marksPlaces { screens.forEach(readPicture) }
        return about.note
    }

    /// Draws what this piece of the answer completes, and returns the part of it that is to be spoken.
    func words(in piece: String) -> String {
        if !piece.isEmpty { arrive() }
        return spoken(answer.splitter.lines(in: piece))
    }

    /// Something of the new answer is here, so the one before is over. With drawing off, boards that it is not about go now. A question
    /// that comes to nothing closes no board.
    func arrive() {
        (earlier, that) = (nil, that.afterNextAnswer)
        if aside == nil { guestBoards = [] }  // everything that is open is the person's again
        guard !answer.unrelated.isEmpty else { return }
        boards = boards.filter { $0.isPinned || !answer.unrelated.contains($0.id) }
        answer.unrelated = []
    }

    /// The words that were held back at the end of the answer. The board then takes its final size.
    func finish() -> String {
        let rest = spoken(answer.splitter.lastLines())
        settleBoard()
        noteEnd(isWhole: true)
        answer.pictures = []
        answer.isRunning = false
        dropTextures()
        keep()
        return rest
    }

    /// The answer was stopped. What is on a board stays, because it was said until then.
    /// - Parameter keepsMarks: The person may be about to say "keep that there" or to ask about a mark, so marks stay in view until the words are
    ///   known, and as long as ever if this was no question.
    func stop(keepsMarks: Bool = false) {
        hiding?.cancel()
        if outline != nil { outline = nil }
        settleBoard()
        noteEnd(isWhole: false)
        answer.isRunning = false
        let staying = keepsMarks && (screens.hasMarks || keeper.pointed != nil) || aside != nil && hasLastingMarks ? answer : nil
        if staying == nil { removeMarks() } else { handover.takeAway() }
        dropTextures()
        keep()
        answer = (earlier ?? answer).stopped
        earlier = nil
        guard let staying else { return }
        (answer.marksStay, answer.app) = (staying.marksStay, staying.app)
        voiceEnded()
    }

    /// Goes on with the answer that was stopped, on the board that it drew on. What is there keeps its place wherever that is
    /// possible. A board of this answer that was closed opens again with all that it held, because somebody asked to see more of it.
    /// Nothing is marked or pointed at any more: the screen may have changed since the pictures.
    func resume(isDrawing: Bool) {
        hiding?.cancel()
        lookAway()
        (screens, onPoint, onMark) = ([], nil, nil)
        let last = answer
        let id = last.boardID ?? last.closedID
        let open = boards.first { $0.id == id }
        // The question was about a board that is gone now, and the answer never drew on it.
        let isGone = open == nil && last.boardID != nil && last.boardID != last.drawnID
        let board = (last.closedID == nil ? open?.board : nil) ?? (isGone ? LiveBoard() : last.board)
        answer = Answer(
            isDrawing: isDrawing, pointer: pointer(), board: board, boardID: isGone ? nil : id, drawnID: last.drawnID, linked: last.linked,
            before: boards, isGrowing: true, kept: Set(boards.map(\.id)), repeated: RepeatedLines(isLookedFor: true), isRunning: true,
            lostLines: open == nil ? last.lostLines : 0
        )
    }

    /// The answer was taken back, and with it everything it drew, cleared or moved.
    func withdraw() {
        let isUnanswered = earlier != nil
        if let before = answer.before { boards = before }
        // The shelf only has to hear of a pin that one of these got meanwhile.
        let restored = boards.filter { board in answer.changed.contains { $0.id == board.id } }
        (answer.hasUnsettledBoard, answer.changed, answer.isRunning) = (false, restored, false)
        stop()
        keeper.forget()
        that.rewritten = nil
        if !isUnanswered { answer = Answer() }  // nobody can ask for more of it
    }

    /// Closes everything but pinned boards, which the person keeps whatever becomes of the conversation.
    func forget() {
        (answer.hasUnsettledBoard, answer.changed) = (false, [])
        stop()
        lookAway()
        handover.forget()
        keeper.forget()
        // A text is one thing, whichever of its sheets was pinned.
        let pinned = boards.filter { ContinuedText.sheets(of: $0, among: boards).contains(where: \.isPinned) }
        (screens, boards, answer, that) = ([], pinned, Answer(), WhatIsMeant())
    }

    func spoken(_ lines: [AnswerLine]) -> String {
        var words = ""
        for line in lines {
            for piece in line.pieces {
                answer.hasGoneOn = piece.isWords ?? answer.hasGoneOn
                switch piece {
                case let .speech(text): words += text
                case let .draw(command): draw(command.onWholeScreen(parts()).fitted(to: keeper.fit(), on: screens))
                case let .math(command): draw(command)
                }
            }
            if line.isLostMath { answer.lostLines += 1 }
        }
        return words
    }

    // MARK: - Drawing

    private func draw(_ command: DrawCommand) {
        if case let .point(at, label, screen) = command {
            answer.hasPointed = true
            lookAway()
            takeScreens()
            if marksPlaces { return markPlace(of: command) }
            if let shown = screens.first(where: { $0.id == screen }), let area = shown.area(of: command) {
                keeper.pointed(at: command, on: shown, isTold: !answer.marksStay)
                answer.pointedAt += [CGRect(center: area, size: Layout.pointArea)]
                handover.show(command, at: area)
                makeWay()
            }
            onPoint?(PointTarget(x: at.x, y: at.y, label: label, screen: screen))
            return
        }
        guard answer.isDrawing else { return }
        if let screen = command.screen { mark(command, onScreen: screen) } else { drawOnBoard(.draw(command)) }
    }

    /// A line for a board, with or without math. Text comes through `draw(_: MathCommand)`, because one board may not hold it.
    func drawOnBoard(_ piece: ReplyPiece) {
        guard answer.isDrawing else { return }
        if piece == .draw(.clear) { return wipe() }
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
        if !answer.repeated.isLookedFor || answer.board != known { show(answer.board, isDone: false) }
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
        (answer.board, answer.boardID) = (answer.repeated.isLookedFor ? same?.board ?? LiveBoard() : LiveBoard(), same?.id)
        answer.linked = Linked(continues: same?.continues)
    }

    private func wipe() {
        if aside?.keepsMarks != true { removeMarks() }
        boards = boards.filter { $0.isPinned || isAside($0) }
        (answer.board, answer.boardID, answer.hasUnsettledBoard, answer.linked) = (LiveBoard(), nil, false, Linked())
    }

    func settleBoard() {
        guard answer.hasUnsettledBoard, answer.board.hasContent else { return }
        show(answer.board, isDone: true)
    }
}

// MARK: - Boards

extension Drawings {
    private var openBoard: OpenBoard? { answer.boardID.flatMap { id in boards.first { $0.id == id } } }
    /// The open board as it was before this answer.
    private var original: OpenBoard? { answer.before?.first { $0.id == answer.boardID } }
    /// How many lines of math the open board lost in this answer and before.
    var lostLines: Int { answer.lostLines + (answer.newBoards == 0 ? original?.lostLines ?? 0 : 0) }

    /// Lays the board out anew and puts it where it covers nothing that is being talked about. A board from before a held rung only gets
    /// longer, if there is room for that.
    func show(_ board: LiveBoard, isDone: Bool, isPinned: Bool = false) {
        let open = openBoard
        let placement = placement()
        guard let display = open.map({ placement.room(around: $0.frame) }) ?? placement.rooms.first else { return }
        let room = open?.room ?? BoardRoom(on: display.size, isGrowing: answer.isGrowing)
        let (sheet, paper) = BoardSizing.sheet(of: board, in: room.fitted(to: display.size), from: open?.paper, isDone: isDone)
        let size = BoardCard.size(for: paper)
        if let open {
            let frame = placement.resized(open.frame, to: size, isHandPlaced: open.isHandPlaced || open.isPinned)
            let longer = answer.kept.contains(open.id) ? open.continued(with: board, as: sheet, in: display) : nil
            let anew = open.showing(board, sheet.replaying(like: open.laidOut), paper: paper, in: frame)
            let changed = (longer ?? anew).missing(lostLines)
            replace(changed)
            keep(changed)
        } else if let frame = opening(for: size, upTo: BoardCard.size(for: room.reserve(for: board))) {
            // One from the shelf keeps its id, and so does one that had to make room while it was drawn.
            let new = OpenBoard(
                id: answer.boardID ?? UUID(), board: board, laidOut: sheet, paper: paper, room: room, frame: frame, isPinned: isPinned,
                lostLines: lostLines, continues: answer.linked.continues
            )
            answer.boardID = new.id
            boards += [new]
            keep(new)
        }
        (answer.hasDrawn, answer.hasUnsettledBoard, answer.drawnID) = (true, !isDone, answer.boardID)
    }

    /// Tells the shelf about boards that changed. What an answer draws waits for its end, because a refused one takes it back.
    func keep(_ board: OpenBoard? = nil) {
        if let board { answer.changed = answer.changed.filter { $0.id != board.id } + [board] }
        guard !answer.isRunning, !answer.changed.isEmpty else { return }
        noteRewritten()
        onKeep?(answer.changed)
        answer.changed = []
    }

    func replace(_ board: OpenBoard) {
        boards = boards.map { $0.id == board.id ? board : $0 }
    }
}
