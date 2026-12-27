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
            if !gone.isEmpty { closed = closed.filter { !gone.contains($0) } + gone }
        }
    }
    /// The boards that left the screen, whoever closed them, the last one at the end. Some may be open again.
    private(set) var closed: [OpenBoard.ID] = []

    /// Sends the companion to a spot that the answer talks about.
    var onPoint: ((PointTarget) -> Void)?
    /// Called with the middle of every mark, on the desktop.
    var onMark: ((CGPoint) -> Void)?
    /// Wisp's own panel while it is open, which a board should not cover.
    var panelFrame: () -> CGRect? = { nil }
    /// Called with the boards that an answer drew or changed, once it is over, and with one that was pinned or unpinned.
    var onKeep: (([OpenBoard]) -> Void)?
    /// Copies or saves a board, and returns what went wrong.
    var onExport: ((OpenBoard, BoardExport.Way) async -> String?)?
    /// Closes the shelf if it is open, because Escape is for whatever is in front.
    var closesShelf: () -> Bool = { false }

    /// What a board can have of the display with the pointer.
    var room: CGSize {
        let (all, pointer) = (displays(), pointer())
        let home = all.first { NSMouseInRect(pointer, $0.frame, false) } ?? all.first
        return home.map { BoardPlacement.room(of: $0).size } ?? BoardSizing.laptop
    }
    var hasPointed: Bool { answer.hasPointed }
    var hasDrawn: Bool { answer.hasDrawn }

    enum Layout {
        /// How long marks stay after the voice is done.
        static let linger: Duration = .seconds(20)
        static let largestBoard = CGSize(width: 900, height: 560)
        static let narrowestBoard: CGFloat = 560
        /// More would leave no room for the work. The oldest one goes first.
        static let mostBoards = 3
        /// The part of a screen's width that a board starts out with. The rest shows what the user was looking at.
        static let share: CGFloat = 0.45
        /// What the user asks about is around the pointer.
        static let pointerArea = CGSize(width: 140, height: 100)
        static let pointArea = CGSize(width: 90, height: 90)
    }

    /// The answer that is arriving, or the last one.
    private struct Answer {
        let id = UUID()
        var splitter = AnswerSplitter()
        /// False when the user turned drawing off, and once the answer was stopped.
        var isDrawing = false
        /// What the marks are measured in. Dropped as soon as the answer is complete.
        var pictures: [CapturedScreen] = []
        var pointer = CGPoint.zero
        var pointedAt: [CGRect] = []
        var board = LiveBoard()
        /// The open board that this answer draws on.
        var boardID: OpenBoard.ID?
        /// The board as it was before this answer changed it.
        var original: OpenBoard?
        /// The boards that this answer cleared.
        var cleared: [OpenBoard] = []
        /// What it drew or changed, as it is now, also if that has left the screen.
        var changed: [OpenBoard] = []
        var isRunning = false
        /// The user closed the board, so the rest of the answer must not bring it back.
        var isBoardClosed = false
        var hasPointed = false, hasDrawn = false, hasUnsettledBoard = false
    }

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
    /// so that Claude can change it, add another one, or clear it. With drawing off nobody could clear a board, so then only
    /// those stay that are pinned or that the question names.
    func begin(question: String, on pictures: [CapturedScreen], isDrawing: Bool) -> String? {
        hiding?.cancel()
        let named = boards.last { BoardQuestion.isAbout($0.board, question) }
        let staying = isDrawing ? boards : boards.filter { $0.isPinned || $0.id == named?.id }
        if staying != boards { boards = staying }
        let subject = named ?? staying.last
        screens = pictures.enumerated().map { index, picture in
            DrawnScreen(id: index + 1, displayFrame: picture.displayFrame, picture: picture.image.size)
        }
        answer = Answer(
            isDrawing: isDrawing, pictures: pictures, pointer: pointer(), board: subject?.board ?? LiveBoard(),
            boardID: subject?.id, original: subject, isRunning: true
        )
        if isDrawing { screens.forEach(readPicture) }
        return subject.map { BoardText.note(for: $0.board) }
    }

    /// Draws what this piece of the answer completes, and returns the part of it that is to be spoken.
    func words(in piece: String) -> String { spoken(answer.splitter.feed(piece)) }

    /// The words that were held back at the end of the answer. The board then takes its final size.
    func finish() -> String {
        let rest = spoken(answer.splitter.finish())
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

    /// The answer was taken back, and with it everything it drew.
    func withdraw() {
        if let changed = answer.boardID {
            let original = answer.original.flatMap { $0.id == changed ? $0 : nil }
            boards = boards.compactMap { $0.id == changed ? original : $0 }
        }
        boards = answer.cleared + boards
        (answer.hasUnsettledBoard, answer.changed) = (false, [])
        stop()
    }

    /// Closes everything, pinned boards included.
    func forget() {
        (answer.hasUnsettledBoard, answer.changed) = (false, [])
        stop()
        boards = []
    }

    private func spoken(_ pieces: [ReplyPiece]) -> String {
        var words = ""
        for piece in pieces {
            switch piece {
            case let .speech(text): words += text
            case let .draw(command): draw(command)
            case .math: drawOnBoard(piece)
            }
        }
        return words
    }

    // MARK: - Drawing

    private func draw(_ command: DrawCommand) {
        if case let .point(at, label, screen) = command {
            answer.hasPointed = true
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
        guard answer.isDrawing, !answer.isBoardClosed else { return }
        if piece == .draw(.clear) { return wipe() }
        if let title = Self.newTitle(in: piece), let open = openBoard, open.board.title != title {
            settleBoard()
            (answer.board, answer.boardID) = (LiveBoard(), nil)  // the open one stays, and this one goes beside it
        }
        answer.board = answer.board.applying(piece)
        if answer.board.hasContent { show(answer.board, isDone: false) }
    }

    /// The title of the board that this line starts, or nil for any other line.
    private static func newTitle(in piece: ReplyPiece) -> String? {
        switch piece {
        case let .draw(.board(_, title)), let .math(.board(_, title)): return title
        case .speech, .draw, .math: return nil
        }
    }

    private func wipe() {
        removeMarks()
        answer.cleared += boards.filter { !$0.isPinned }.map { $0.id == answer.original?.id ? answer.original ?? $0 : $0 }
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

    /// Lays the board out anew and puts it where it covers nothing that is being talked about.
    private func show(_ board: LiveBoard, isDone: Bool, isPinned: Bool = false) {
        let open = openBoard
        let placement = placement()
        guard let room = open.map({ placement.room(around: $0.frame) }) ?? placement.rooms.first else { return }
        let (sheet, paper) = BoardSizing.sheet(of: board, in: room.size, from: open?.paper, isDone: isDone)
        let size = BoardCard.size(for: paper)
        if let open {
            let frame = placement.resized(open.frame, to: size, isHandPlaced: open.isHandPlaced || open.isPinned)
            let changed = open.showing(board, sheet, paper: paper, in: frame)
            replace(changed)
            keep(changed)
        } else if let frame = placement.opening(for: size, upTo: BoardCard.size(for: BoardSizing.usualPaper(in: room.size))) {
            // A board that had to make room while it was drawn comes back as the same one.
            let new = OpenBoard(id: answer.boardID ?? UUID(), board: board, laidOut: sheet, paper: paper, frame: frame, isPinned: isPinned)
            answer.boardID = new.id
            boards = Self.thinned(boards + [new])
            keep(new)
        }
        (answer.hasDrawn, answer.hasUnsettledBoard) = (true, !isDone)
    }

    /// Tells the shelf about boards that changed. What an answer draws waits for its end, because a refused one takes it back.
    private func keep(_ board: OpenBoard? = nil) {
        if let board { answer.changed = answer.changed.filter { $0.id != board.id } + [board] }
        guard !answer.isRunning, !answer.changed.isEmpty else { return }
        onKeep?(answer.changed)
        answer.changed = []
    }

    /// Enough for a usual board of its kind, so that the sheet keeps its size while the board fills.
    nonisolated static func openingHeight(of board: LiveBoard) -> CGFloat {
        guard !board.hasMath else { return 360 }
        switch board.ink.kind {
        case .flow: return 360
        case .timeline: return 400
        case .tree, .compare: return 420
        case .chart: return 440
        case .cycle: return Layout.largestBoard.height  // even three things in a ring are this high
        }
    }

    private static func thinned(_ boards: [OpenBoard]) -> [OpenBoard] {
        let excess = boards.filter { !$0.isPinned }.dropLast(Layout.mostBoards).map(\.id)
        return boards.filter { !excess.contains($0.id) }
    }

    /// Moves boards aside when something new on the screen turns out to be under them.
    private func makeWay() {
        for board in boards where !board.isHandPlaced && !board.isPinned {
            let frame = placement(for: board.id).resized(board.frame, to: board.frame.size, isHandPlaced: false, mayLeave: true)
            if frame != board.frame { replace(board.at(frame, byHand: false)) }
        }
    }

    private func placement() -> BoardPlacement { placement(for: answer.boardID) }

    private func placement(for id: OpenBoard.ID?) -> BoardPlacement {
        let pointer = answer.pointer
        let all = displays()
        let home = all.filter { NSMouseInRect(pointer, $0.frame, false) }
        let aroundPointer = CGRect(center: CGRect(origin: pointer, size: .zero), size: Layout.pointerArea)
        let others = boards.filter { $0.id != id }.map(\.frame)
        return BoardPlacement(
            displays: home + all.filter { !home.contains($0) },
            keepClear: screens.flatMap(\.markedAreas) + answer.pointedAt + others + [aroundPointer] + [panelFrame()].compactMap { $0 }
        )
    }

    private func replace(_ board: OpenBoard) {
        boards = boards.map { $0.id == board.id ? board : $0 }
    }

    // MARK: What the user does with them

    func move(_ id: OpenBoard.ID, to origin: CGPoint) {
        guard let board = boards.first(where: { $0.id == id }) else { return }
        replace(board.at(CGRect(origin: origin, size: board.frame.size), byHand: true))
    }

    func togglePin(_ id: OpenBoard.ID) {
        guard let board = boards.first(where: { $0.id == id }) else { return }
        let pinned = board.pinned(!board.isPinned)
        replace(pinned)
        if answer.changed.contains(where: { $0.id == id }) { keep(pinned) } else { onKeep?([pinned]) }
    }

    func close(_ id: OpenBoard.ID) {
        if id == answer.boardID { (answer.isBoardClosed, answer.hasUnsettledBoard) = (true, false) }
        boards = boards.filter { $0.id != id }
    }

    /// Puts a board from the shelf back on the screen, in a free place. From then on it is like any other. An answer that is
    /// being drawn goes on with its own board. Returns false when that changes nothing, because the board is open already.
    @discardableResult
    func open(_ board: LiveBoard, id: OpenBoard.ID, isPinned: Bool) -> Bool {
        guard !boards.contains(where: { $0.id == id }) else { return false }
        let running = answer
        answer = Answer(pointer: pointer(), boardID: id, isRunning: true)
        show(board, isDone: true, isPinned: isPinned)
        answer = running
        return boards.contains { $0.id == id }
    }

    /// Closes a board that was deleted from the shelf. The rest of an answer must not put it back there.
    func discard(_ id: OpenBoard.ID) {
        close(id)
        answer.changed = answer.changed.filter { $0.id != id }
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
        boards = boards.map { board in
            let isInView = frames.contains { $0.intersection(board.frame).area > board.frame.area / 2 }
            return isInView ? board : board.at(placement.resized(board.frame, to: board.frame.size, isHandPlaced: true), byHand: false)
        }
    }
}
