import AppKit
import WispCanvas
import WispCore

/// Draws while Wisp talks. It takes the draw lines out of an answer as it streams in, hands back the words, and keeps the marks
/// and boards that are on the screens. `DrawingWindows` shows them.
///
/// Marks belong to the picture they were measured in, so they go soon after the voice. A board stays until the next question
/// that is not about it, or until it is closed. A pinned board stays until it is closed.
@MainActor
final class Drawings: ObservableObject {
    /// Said for an answer that only draws. Nothing of a draw line is ever spoken, its labels included.
    static let wordsForSilence = "Here, take a look."

    @Published private(set) var screens: [DrawnScreen] = []
    @Published private(set) var boards: [OpenBoard] = []

    /// Sends the companion to a spot that the answer talks about.
    var onPoint: ((PointTarget) -> Void)?
    /// Called with the middle of every mark, on the desktop.
    var onMark: ((CGPoint) -> Void)?
    /// Wisp's own panel while it is open, which a board should not cover.
    var panelFrame: () -> CGRect? = { nil }

    var hasPointed: Bool { answer.hasPointed }
    var hasDrawn: Bool { answer.hasDrawn }

    private enum Layout {
        /// How long marks stay after the voice is done.
        static let linger: Duration = .seconds(20)
        static let largestBoard = CGSize(width: 900, height: 560)
        static let narrowestBoard: CGFloat = 560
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
        var board = Board()
        /// The open board that this answer draws on.
        var boardID: OpenBoard.ID?
        /// The board as it was before this answer changed it.
        var original: OpenBoard?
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

    /// Starts the answer to a question about these pictures. Returns the open board as text if the question is about it;
    /// if not, the board closes, unless it is pinned.
    func begin(question: String, on pictures: [CapturedScreen], isDrawing: Bool) -> String? {
        hiding?.cancel()
        let subject = boards.last { BoardQuestion.isAbout($0.board, question) }
        let staying = boards.filter { $0.isPinned || $0.id == subject?.id }
        if staying != boards { boards = staying }
        screens = pictures.enumerated().map { index, picture in
            DrawnScreen(id: index + 1, displayFrame: picture.displayFrame, picture: picture.image.size)
        }
        answer = Answer(
            isDrawing: isDrawing, pictures: pictures, pointer: pointer(), board: subject?.board ?? Board(),
            boardID: subject?.id, original: subject
        )
        return subject.map { BoardText.note(for: $0.board) }
    }

    /// Draws what this piece of the answer completes, and returns the part of it that is to be spoken.
    func words(in piece: String) -> String { spoken(answer.splitter.feed(piece)) }

    /// The words that were held back at the end of the answer. The board then takes its final size.
    func finish() -> String {
        let rest = spoken(answer.splitter.finish())
        settleBoard()
        answer.pictures = []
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
        answer = Answer()
    }

    /// The answer was taken back, and with it everything it drew.
    func withdraw() {
        if let changed = answer.boardID {
            let original = answer.original.flatMap { $0.id == changed ? $0 : nil }
            boards = boards.compactMap { $0.id == changed ? original : $0 }
        }
        answer.hasUnsettledBoard = false
        stop()
    }

    /// Closes everything, pinned boards included.
    func forget() {
        answer.hasUnsettledBoard = false
        stop()
        boards = []
    }

    private func spoken(_ pieces: [Piece]) -> String {
        var words = ""
        for piece in pieces {
            switch piece {
            case let .speech(text): words += text
            case let .draw(command): draw(command)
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
        if let screen = command.screen { mark(command, onScreen: screen) } else { drawOnBoard(command) }
    }

    /// Nothing is drawn on a screen that does not exist, or that was unplugged or moved since the picture.
    private func mark(_ command: DrawCommand, onScreen number: Int) {
        guard let screen = screens.first(where: { $0.id == number }),
              displays().contains(where: { $0.frame == screen.displayFrame }), let area = screen.area(of: command) else { return }
        if screen.marks.isEmpty { readPicture(of: screen) }
        screens = screens.map { $0.id == number ? $0.adding(command) : $0 }
        answer.hasDrawn = true
        makeWay()
        onMark?(CGPoint(x: area.midX, y: area.midY))
    }

    /// Takes some 20 ms, so it does not happen on the main thread.
    private func readPicture(of screen: DrawnScreen) {
        guard screen.texture == nil, answer.pictures.indices.contains(screen.id - 1) else { return }
        let (jpeg, size, owner) = (answer.pictures[screen.id - 1].image.jpeg, screen.displayFrame.size, answer.id)
        Task { [weak self] in
            let texture = await Task.detached(priority: .userInitiated) { ScreenTexture(data: jpeg, size: size) }.value
            guard let self, self.answer.id == owner else { return }
            self.screens = self.screens.map { $0.id == screen.id ? $0.with(texture: texture) : $0 }
        }
    }

    private func drawOnBoard(_ command: DrawCommand) {
        guard !answer.isBoardClosed else { return }
        if command == .clear { return wipe() }
        if case let .board(_, title) = command, let open = openBoard, open.isPinned, open.board.title != title {
            answer.boardID = nil  // a pinned board is kept, so another one opens
        }
        answer.board = answer.board.applying(command)
        if answer.board.hasContent { show(answer.board, isDone: false) }
    }

    private func wipe() {
        removeMarks()
        if let open = openBoard, !open.isPinned { boards = boards.filter { $0.id != open.id } }
        (answer.board, answer.boardID, answer.hasUnsettledBoard) = (Board(), nil, false)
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
    private func show(_ board: Board, isDone: Bool) {
        let open = openBoard
        let placement = placement()
        guard let room = open.map({ placement.room(around: $0.frame) }) ?? placement.rooms.first else { return }
        let most = BoardCard.paper(in: room.size)
        let usual = CGSize(
            width: min(max(room.width * Layout.share, Layout.narrowestBoard), Layout.largestBoard.width, most.width),
            height: min(Layout.largestBoard.height, most.height)
        )
        let laidOut = BoardLayout.layout(board, preferring: usual, upTo: most)
        let sheet = isDone ? laidOut.settled() : laidOut.growing()
        let size = BoardCard.size(for: sheet)
        if let open {
            let frame = placement.resized(open.frame, to: size, isHandPlaced: open.isHandPlaced || open.isPinned)
            replace(open.showing(board, sheet, in: frame))
        } else if let frame = placement.opening(for: size, upTo: BoardCard.size(for: usual)) {
            let new = OpenBoard(id: UUID(), board: board, laidOut: sheet, frame: frame)
            answer.boardID = new.id
            boards += [new]
        }
        (answer.hasDrawn, answer.hasUnsettledBoard) = (true, !isDone)
    }

    /// Moves the board aside when something new on the screen turns out to be under it.
    private func makeWay() {
        guard let open = openBoard, !open.isHandPlaced, !open.isPinned else { return }
        let frame = placement().resized(open.frame, to: open.frame.size, isHandPlaced: false, mayLeave: true)
        if frame != open.frame { replace(open.at(frame, byHand: false)) }
    }

    private func placement() -> BoardPlacement {
        let pointer = answer.pointer
        let all = displays()
        let home = all.filter { NSMouseInRect(pointer, $0.frame, false) }
        let aroundPointer = CGRect(center: CGRect(origin: pointer, size: .zero), size: Layout.pointerArea)
        let others = boards.filter { $0.id != answer.boardID }.map(\.frame)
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
        replace(board.pinned(!board.isPinned))
    }

    func close(_ id: OpenBoard.ID) {
        if id == answer.boardID { (answer.isBoardClosed, answer.hasUnsettledBoard) = (true, false) }
        boards = boards.filter { $0.id != id }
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
