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
    @Published private(set) var boards: [OpenBoard] = []

    /// Sends the companion to a spot that the answer talks about.
    var onPoint: ((PointTarget) -> Void)?
    /// Called with the middle of every mark, on the desktop.
    var onMark: ((CGPoint) -> Void)?
    /// Wisp's own panel while it is open, which a board should not cover.
    var panelFrame: () -> CGRect? = { nil }
    /// Whether that panel takes the typing. Then Escape is meant for it and closes no board.
    @Published var isPanelTyping = false

    var hasPointed: Bool { answer.hasPointed }
    var hasDrawn: Bool { answer.hasDrawn }
    /// The board that the last answer drew is not open any more.
    var hasLostBoard: Bool { (earlier ?? answer).drawnID.map { id in !boards.contains { $0.id == id } } ?? false }

    private enum Layout {
        /// How long marks stay after the voice is done.
        static let linger: Duration = .seconds(20)
        /// So many always stay open. Beyond that the oldest one goes when no display has a free place for a new one.
        static let boardsThatStay = 3
        /// What the user asks about is around the pointer.
        static let pointerArea = CGSize(width: 140, height: 100)
        /// The companion and its aura beside the thing it points at.
        static let pointArea = CGSize(width: 106, height: 106)
    }

    /// What the user closed while the answer was on its way.
    private enum Closed {
        /// The board that the question seemed to be about. Lines that change it go nowhere, but the answer can start another one.
        case subject
        /// A board of this answer, so the rest of the answer must not bring it back.
        case own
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
        /// The open board that this answer draws on, or would change.
        var boardID: OpenBoard.ID?
        /// The board that it drew on last.
        var drawnID: OpenBoard.ID?
        var closed: Closed?
        /// All boards as they were before this answer, for when it is taken back. Nil when there is no answer.
        var before: [OpenBoard]?
        /// The boards that the pointer was on when the question began.
        var underPointer: Set<OpenBoard.ID> = []
        /// More will be added later to what this answer draws, so its boards leave room for that.
        var isGrowing = false
        /// The boards that were there before a held rung goes on, and where it repeats itself. Empty for an answer from Claude.
        var kept: Set<OpenBoard.ID> = []
        var repeated: RepeatedLines?
        var hasPointed = false, hasDrawn = false, hasUnsettledBoard = false
    }

    private let displays: @MainActor () -> [Display]
    private let pointer: () -> CGPoint
    private var answer = Answer()
    /// The answer before, until something of the new one is here. A question that comes to nothing leaves it as it was.
    private var earlier: Answer?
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
    /// clear a board, so then only those stay that are pinned or that the question is about.
    /// - Parameter isGrowing: Whether more may be added to the answer later, see `resume(isDrawing:)`.
    func begin(question: String, on pictures: [CapturedScreen], isDrawing: Bool, isGrowing: Bool = false) -> String? {
        hiding?.cancel()
        earlier = earlier ?? answer
        let pointer = pointer()
        let place = BoardQuestion.subject(
            of: question, among: boards.map(\.board), underPointer: boards.lastIndex { $0.frame.contains(pointer) }
        )
        let asked = place.map { boards[$0] }
        let staying = isDrawing ? boards : boards.filter { $0.isPinned || $0.id == asked?.id }
        if staying != boards { boards = staying }
        let subject = asked ?? staying.last
        screens = pictures.enumerated().map { index, picture in
            DrawnScreen(id: index + 1, displayFrame: picture.displayFrame, picture: picture.image.size)
        }
        answer = Answer(
            isDrawing: isDrawing, pictures: pictures, pointer: pointer, board: subject?.board ?? LiveBoard(), boardID: subject?.id,
            before: staying, underPointer: Set(staying.filter { $0.frame.contains(pointer) }.map(\.id)), isGrowing: isGrowing
        )
        if isDrawing { screens.forEach(readPicture) }
        return subject.map { subject in
            BoardText.note(for: subject.board, besides: staying.filter { $0.id != subject.id }.map(\.board.title))
        }
    }

    /// Draws what this piece of the answer completes, and returns the part of it that is to be spoken.
    func words(in piece: String) -> String {
        if !piece.isEmpty { earlier = nil }
        return spoken(answer.splitter.feed(piece))
    }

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
        let last = earlier ?? answer
        answer = Answer(board: last.board, boardID: last.boardID, drawnID: last.drawnID)
        earlier = nil
    }

    /// Goes on with the answer that was stopped, on the board that it drew on. What is there keeps its place wherever that is
    /// possible. A board of this answer that was closed opens again with all that it held, because somebody asked to see more of it.
    /// Nothing is marked or pointed at any more: the screen may have changed since the pictures.
    func resume(isDrawing: Bool) {
        hiding?.cancel()
        (screens, onPoint, onMark) = ([], nil, nil)
        let open = openBoard
        let isGone = open == nil && answer.boardID != nil && answer.boardID != answer.drawnID
        answer = Answer(
            isDrawing: isDrawing, pointer: pointer(), board: open?.board ?? (isGone ? LiveBoard() : answer.board), boardID: open?.id,
            drawnID: answer.drawnID, before: boards, isGrowing: true, kept: Set(boards.map(\.id)), repeated: RepeatedLines()
        )
    }

    /// The answer was taken back, and with it everything it drew, cleared or moved.
    func withdraw() {
        if let before = answer.before { boards = before }
        answer.hasUnsettledBoard = false
        stop()
    }

    /// Closes everything, pinned boards included.
    func forget() {
        answer.hasUnsettledBoard = false
        stop()
        (boards, answer) = ([], Answer())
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
        guard answer.isDrawing else { return }
        if piece == .draw(.clear) { return wipe() }
        let title = piece.newTitle
        if title != nil, answer.closed == .subject { answer.closed = nil }
        guard answer.closed == nil else { return keepForLater(piece) }
        if let title, answer.board.isEmpty || answer.board.title != title {
            settleBoard()
            // The open one stays. This one goes beside it, or takes the place of the one that has its title.
            let same = boards.last { $0.board.title == title }
            (answer.board, answer.boardID) = (answer.repeated == nil ? LiveBoard() : same?.board ?? LiveBoard(), same?.id)
        }
        if answer.repeated?.contain(piece, on: answer.board) == true { return }
        answer.board = answer.board.applying(piece)
        if answer.board.hasContent { show(answer.board, isDone: false) }
    }

    /// A line for a board that the user closed. One that this answer drew may be asked for again later.
    private func keepForLater(_ piece: ReplyPiece) {
        answer.hasDrawn = true
        guard answer.closed == .own, answer.repeated?.contain(piece, on: answer.board) != true else { return }
        answer.board = answer.board.applying(piece)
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

    /// Lays the board out anew and puts it where it covers nothing that is being talked about.
    private func show(_ board: LiveBoard, isDone: Bool) {
        let open = openBoard
        let placement = placement()
        guard let display = open.map({ placement.room(around: $0.frame) }) ?? placement.rooms.first else { return }
        let room = open?.room ?? BoardRoom(on: display.size)
        let fitted = room.fitted(to: display.size)
        let laidOut = SheetLayout.layout(board, preferring: fitted.usual, upTo: fitted.most)
        let start = open?.paper ?? room.paper(for: board)
        let grown = isDone ? laidOut.finished() : laidOut.growing()
        let sheet = answer.isGrowing ? grown.leavingRoom(on: start.width) : grown
        let paper = CGSize(width: max(start.width, sheet.size.width), height: max(start.height, sheet.size.height))
        let size = BoardCard.size(for: paper)
        if let open, answer.kept.contains(open.id), let longer = open.continued(with: board, as: sheet, in: display) {
            replace(longer)
        } else if let open {
            let frame = placement.resized(open.frame, to: size, isHandPlaced: open.isHandPlaced || open.isPinned)
            replace(open.showing(board, sheet, paper: paper, in: frame))
        } else if let frame = opening(for: size, upTo: BoardCard.size(for: room.usual)) {
            let new = OpenBoard(id: UUID(), board: board, laidOut: sheet, paper: paper, room: room, frame: frame)
            answer.boardID = new.id
            boards += [new]
        }
        (answer.hasDrawn, answer.hasUnsettledBoard, answer.drawnID) = (true, !isDone, answer.boardID)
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

    private func placement(for id: OpenBoard.ID?) -> BoardPlacement {
        let pointer = answer.pointer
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

    private func replace(_ board: OpenBoard) {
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
        change(id) { $0.pinned(!board.isPinned) }
    }

    func close(_ id: OpenBoard.ID) {
        if id == answer.boardID {
            answer.closed = id == answer.drawnID ? .own : .subject
            if answer.closed == .subject { answer.board = LiveBoard() }
            (answer.boardID, answer.hasUnsettledBoard) = (nil, false)
        }
        boards = boards.filter { $0.id != id }
        answer.before = answer.before?.filter { $0.id != id }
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
