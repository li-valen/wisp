import AppKit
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

    @Published private(set) var screens: [DrawnScreen] = []
    @Published private(set) var boards: [OpenBoard] = [] {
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
    /// Whether that panel takes the typing. Then Escape is meant for it and closes no board.
    @Published var isPanelTyping = false
    /// Called with the boards that an answer drew or changed, once it is over, and with one that was pinned or unpinned.
    var onKeep: (([OpenBoard]) -> Void)?
    /// Copies or saves a board, and returns what went wrong.
    var onExport: ((OpenBoard, BoardExport.Way) async -> String?)?
    /// Closes the shelf if it is open, because Escape is for whatever is in front.
    var closesShelf: () -> Bool = { false }
    /// The plane that "again" means now, see PlayAgain.swift. Nothing else sets it.
    var shownPlane: OpenBoard.ID?

    /// What a board can have of the display with the pointer.
    var room: CGSize { placement(for: nil, at: pointer()).rooms.first?.size ?? BoardSizing.laptop }
    var hasPointed: Bool { answer.hasPointed }
    var hasDrawn: Bool { answer.hasDrawn }
    /// The board that this answer started last, unless the user closed it. One with the title of an open board has its id.
    var newBoard: OpenBoard? { answer.newBoards > 0 || !(answer.before ?? []).contains { $0.id == answer.boardID } ? openBoard : nil }
    var hasSeveralNewBoards: Bool { answer.newBoards > 1 }
    var boardAtPointer: OpenBoard? { boards.last { $0.frame.contains(pointer()) } }

    private let displays: @MainActor () -> [Display]
    private let pointer: () -> CGPoint
    private var answer = Answer()
    private var hiding: Task<Void, Never>?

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
    /// clear a board, so then only those stay that are pinned, that were `circled` while asking or that the question is about.
    /// The last one that was circled is what it is about.
    func begin(question: String, on pictures: [CapturedScreen], isDrawing: Bool, circled: [OpenBoard.ID] = []) -> String? {
        hiding?.cancel()
        lookAway()
        let pointer = pointer()
        let place = BoardQuestion.subject(
            of: question, among: boards.map(\.board), underPointer: boards.lastIndex { $0.frame.contains(pointer) }
        )
        let asked = boards.last { $0.id == circled.last } ?? place.map { boards[$0] }
        let staying = isDrawing ? boards : boards.filter { $0.isPinned || $0.id == asked?.id || circled.contains($0.id) }
        if staying != boards { boards = staying }
        let subject = asked ?? staying.last
        screens = pictures.enumerated().map { index, picture in
            DrawnScreen(id: index + 1, displayFrame: picture.displayFrame, picture: picture.image.size)
        }
        answer = Answer(
            isDrawing: isDrawing, pictures: pictures, pointer: pointer, board: subject?.board ?? LiveBoard(), boardID: subject?.id,
            before: staying, underPointer: Set(staying.filter { $0.frame.contains(pointer) }.map(\.id)), isRunning: true
        )
        if isDrawing { screens.forEach(readPicture) }
        return subject.map { subject in
            BoardText.note(for: subject.board, besides: staying.filter { $0.id != subject.id }.map(\.board.title))
        }
    }

    /// Draws what this piece of the answer completes, and returns the part of it that is to be spoken.
    func words(in piece: String) -> String { spoken(answer.splitter.lines(in: piece)) }

    /// The words that were held back at the end of the answer. The board then takes its final size.
    func finish() -> String {
        let rest = spoken(answer.splitter.lastLines())
        settleBoard()
        answer.pictures = []
        answer.isRunning = false
        keep()
        return rest
    }

    /// Call this when the voice is done, which can be long after the answer arrived.
    func voiceEnded() {
        hiding?.cancel()
        guard screens.contains(where: { !$0.marks.isEmpty }) else { return }
        hiding = Task { [weak self] in
            // Sleeping only fails when it was cancelled, because a new answer draws now.
            do { try await Task.sleep(for: Layout.linger) } catch { return }
            self?.removeMarks()
        }
    }

    /// The answer was stopped. What is on a board stays, because it was said until then.
    func stop() {
        hiding?.cancel()
        settleBoard()
        removeMarks()
        answer.isRunning = false
        keep()
        answer = Answer()
    }

    /// The answer was taken back, and with it everything it drew, cleared or moved.
    func withdraw() {
        if let before = answer.before { boards = before }
        // The shelf only has to hear of a pin that one of these got meanwhile.
        let restored = boards.filter { board in answer.changed.contains { $0.id == board.id } }
        (answer.hasUnsettledBoard, answer.changed) = (false, restored)
        stop()
    }

    /// Closes everything, pinned boards included.
    func forget() {
        (answer.hasUnsettledBoard, answer.changed) = (false, [])
        stop()
        lookAway()
        boards = []
    }

    private func spoken(_ lines: [AnswerLine]) -> String {
        var words = ""
        for line in lines {
            for piece in line.pieces {
                switch piece {
                case let .speech(text): words += text
                case let .draw(command): draw(command)
                case .math: drawOnBoard(piece)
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
            if let area = screens.first(where: { $0.id == screen })?.area(of: command) {
                answer.pointedAt += [CGRect(center: area, size: Layout.pointArea)]
                makeWay()
            }
            onPoint?(PointTarget(x: at.x, y: at.y, label: label, screen: screen))
            return
        }
        guard answer.isDrawing else { return }
        if let screen = command.screen { mark(command, onScreen: screen) } else { drawOnBoard(.draw(command)) }
    }

    /// Nothing is drawn on a screen that does not exist, or that was unplugged or moved since the picture.
    private func mark(_ command: DrawCommand, onScreen number: Int) {
        guard let screen = screens.first(where: { $0.id == number }),
              displays().contains(where: { $0.frame == screen.displayFrame }), let area = screen.area(of: command) else { return }
        screens = screens.map { $0.id == number ? $0.adding(command) : $0 }
        answer.hasDrawn = true
        lookAway()
        makeWay()
        onMark?(CGPoint(x: area.midX, y: area.midY))
    }

    /// Finds out where there is something to read. That takes some 20 ms, so it happens off the main thread and before Claude
    /// answers. Marks that are there already keep the shape they have.
    private func readPicture(of screen: DrawnScreen) {
        guard screen.texture == nil, answer.pictures.indices.contains(screen.id - 1) else { return }
        let (jpeg, size, owner) = (answer.pictures[screen.id - 1].image.jpeg, screen.displayFrame.size, answer.id)
        Task { [weak self] in
            let texture = await Task.detached(priority: .userInitiated) { ScreenTexture(data: jpeg, size: size) }.value
            guard let self, self.answer.id == owner else { return }
            self.screens = self.screens.map { $0.id == screen.id && $0.marks.isEmpty ? $0.with(texture: texture) : $0 }
        }
    }

    /// A line for a board, with or without math.
    private func drawOnBoard(_ piece: ReplyPiece) {
        guard answer.isDrawing else { return }
        if piece == .draw(.clear) { return wipe() }
        let title = piece.newTitle
        if title != nil, answer.closed == .subject { answer.closed = nil }
        guard answer.closed == nil else { return answer.hasDrawn = true }
        if let title, openBoard?.board.title != title {
            settleBoard()
            // The open one stays. This one goes beside it, or takes the place of the one that has its title.
            (answer.board, answer.boardID) = (LiveBoard(), boards.last { $0.board.title == title }?.id)
        }
        if title != nil { (answer.newBoards, answer.lostLines) = (answer.newBoards + 1, 0) }
        answer.board = answer.board.applying(piece)
        guard answer.board.hasContent else { return }
        let wasOpen = openBoard != nil
        show(answer.board, isDone: false)
        if let id = answer.boardID { drew(piece, on: id, wasOpen: wasOpen) }
    }

    private func wipe() {
        removeMarks()
        boards = boards.filter(\.isPinned)
        (answer.board, answer.boardID, answer.hasUnsettledBoard) = (LiveBoard(), nil, false)
    }

    private func settleBoard() {
        guard answer.hasUnsettledBoard, answer.board.hasContent else { return }
        show(answer.board, isDone: true)
    }

    private func removeMarks() {
        guard screens.contains(where: { !$0.marks.isEmpty }) else { return }
        screens = screens.map { $0.cleared() }
    }
}

// MARK: - Boards

extension Drawings {
    private var openBoard: OpenBoard? { answer.boardID.flatMap { id in boards.first { $0.id == id } } }
    /// The open board as it was before this answer.
    private var original: OpenBoard? { answer.before?.first { $0.id == answer.boardID } }

    /// Lays the board out anew and puts it where it covers nothing that is being talked about.
    private func show(_ board: LiveBoard, isDone: Bool, isPinned: Bool = false) {
        let open = openBoard
        let lost = answer.lostLines + (answer.newBoards == 0 ? original?.lostLines ?? 0 : 0)
        let placement = placement()
        guard let display = open.map({ placement.room(around: $0.frame) }) ?? placement.rooms.first else { return }
        let room = open?.room ?? BoardRoom(on: display.size)
        let (sheet, paper) = BoardSizing.sheet(of: board, in: room.fitted(to: display.size), from: open?.paper, isDone: isDone)
        let size = BoardCard.size(for: paper)
        if let open {
            let frame = placement.resized(open.frame, to: size, isHandPlaced: open.isHandPlaced || open.isPinned)
            let changed = open.showing(board, sheet.replaying(like: open.laidOut), paper: paper, in: frame).missing(lost)
            replace(changed)
            keep(changed)
        } else if let frame = opening(for: size, upTo: BoardCard.size(for: room.usual)) {
            // One from the shelf keeps its id, and so does one that had to make room while it was drawn.
            let new = OpenBoard(
                id: answer.boardID ?? UUID(), board: board, laidOut: sheet, paper: paper, room: room, frame: frame, isPinned: isPinned,
                lostLines: lost
            )
            answer.boardID = new.id
            boards += [new]
            keep(new)
        }
        (answer.hasDrawn, answer.hasUnsettledBoard, answer.drawnID) = (true, !isDone, answer.boardID)
    }

    /// Tells the shelf about boards that changed. What an answer draws waits for its end, because a refused one takes it back.
    private func keep(_ board: OpenBoard? = nil) {
        if let board { answer.changed = answer.changed.filter { $0.id != board.id } + [board] }
        guard !answer.isRunning, !answer.changed.isEmpty else { return }
        onKeep?(answer.changed)
        answer.changed = []
    }

    /// The place for a new board. Related boards stay open, so old ones only go when there are many and nothing else is free.
    private func opening(for size: CGSize, upTo reserve: CGSize) -> CGRect? {
        while placement().clearOpening(for: size, upTo: reserve) == nil {
            let loose = boards.filter { !$0.isPinned }
            guard loose.count >= Layout.boardsThatStay else { break }
            boards = boards.filter { $0.id != loose[0].id }
        }
        return placement().opening(for: size, upTo: reserve)
    }

    /// Moves boards aside when something new on the screen turns out to be under them.
    private func makeWay() {
        for board in boards where !board.isHandPlaced && !board.isPinned {
            let frame = placement(for: board.id).resized(board.frame, to: board.frame.size, isHandPlaced: false, mayLeave: true)
            if frame != board.frame { replace(board.at(frame, byHand: false)) }
        }
    }

    private func placement() -> BoardPlacement { placement(for: answer.boardID) }

    private func placement(for id: OpenBoard.ID?, at place: CGPoint? = nil) -> BoardPlacement {
        let pointer = place ?? answer.pointer
        let all = displays()
        let home = all.filter { NSMouseInRect(pointer, $0.frame, false) }
        // A board that the user points at to ask about it stays under the pointer.
        let isPointedAt = id.map(answer.underPointer.contains) ?? false
        let aroundPointer = isPointedAt ? [] : [CGRect(center: CGRect(origin: pointer, size: .zero), size: Layout.pointerArea)]
        let others = boards.filter { $0.id != id }.map(\.frame)
        return BoardPlacement(
            displays: home + all.filter { !home.contains($0) },
            keepClear: screens.flatMap(\.markedAreas) + answer.pointedAt + others + aroundPointer + [panelFrame()].compactMap { $0 }
        )
    }

    func replace(_ board: OpenBoard) {
        boards = boards.map { $0.id == board.id ? board : $0 }
    }

    // MARK: What the user does with them

    func move(_ id: OpenBoard.ID, to origin: CGPoint) {
        guard let height = boards.first(where: { $0.id == id })?.frame.height else { return }
        change(id) { board in
            // Its top left corner is where the user put it, whichever size it has.
            let corner = CGPoint(x: origin.x, y: origin.y + (height - board.frame.height))
            return board.at(CGRect(origin: corner, size: board.frame.size), byHand: true)
        }
    }

    func togglePin(_ id: OpenBoard.ID) {
        guard let board = boards.first(where: { $0.id == id }) else { return }
        let pinned = board.pinned(!board.isPinned)
        change(id) { $0.pinned(pinned.isPinned) }
        if answer.changed.contains(where: { $0.id == id }) { keep(pinned) } else { onKeep?([pinned]) }
    }

    func close(_ id: OpenBoard.ID) {
        if id == answer.boardID {
            answer.closed = id == answer.drawnID ? .own : .subject
            (answer.board, answer.boardID, answer.hasUnsettledBoard) = (LiveBoard(), nil, false)
        }
        boards = boards.filter { $0.id != id }
        answer.before = answer.before?.filter { $0.id != id }
    }

    /// Puts a board from the shelf back on the screen, in a free place. From then on it is like any other. An answer that is
    /// being drawn goes on with its own board. Returns false when that changes nothing, because the board is open already.
    @discardableResult
    func open(_ board: LiveBoard, id: OpenBoard.ID, isPinned: Bool, lostLines: Int = 0) -> Bool {
        guard !boards.contains(where: { $0.id == id }) else { return false }
        let running = answer
        answer = Answer(pointer: pointer(), boardID: id, isRunning: true, lostLines: lostLines)
        show(board, isDone: true, isPinned: isPinned)
        answer = running
        guard let opened = boards.first(where: { $0.id == id }) else { return false }
        answer.before? += [opened]
        return true
    }

    /// Closes a board that was deleted from the shelf. The rest of an answer must not put it back there.
    func discard(_ id: OpenBoard.ID) {
        close(id)
        answer.changed = answer.changed.filter { $0.id != id }
    }

    /// What the user does to a board also holds for the board that comes back when the answer is taken back.
    private func change(_ id: OpenBoard.ID, _ change: (OpenBoard) -> OpenBoard) {
        boards = boards.map { $0.id == id ? change($0) : $0 }
        answer.before = answer.before?.map { $0.id == id ? change($0) : $0 }
    }

    // MARK: What the Mac does with them

    /// Another desktop or full-screen app is in front, so the marks point at nothing any more.
    func desktopChanged() { removeMarks() }

    func displaysChanged() {
        let all = displays()
        guard !all.isEmpty else { return }
        let frames = all.map(\.frame)
        screens = screens.map { frames.contains($0.displayFrame) ? $0 : $0.cleared() }
        let placement = placement()
        func inView(_ board: OpenBoard) -> OpenBoard {
            let isInView = frames.contains { $0.intersection(board.frame).area > board.frame.area / 2 }
            return isInView ? board : board.at(placement.resized(board.frame, to: board.frame.size, isHandPlaced: true), byHand: false)
        }
        boards = boards.map(inView)
        answer.before = answer.before?.map(inView)
    }
}
