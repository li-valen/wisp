import CoreGraphics
import WispCanvas
import WispPlayer
import WispVisuals

/// Boards that move: what begins by itself, what a click does, and where one is left. `MotionDesk` plays the stages, and Wisp's plane moves
/// in its own view. Only one of them does at a time.
extension Drawings {
    /// Until a plane has come, moved and settled.
    private static let planeSeconds = PlaneMotion.duration + 0.5

    // MARK: - While an answer arrives

    /// More words of the answer. The first ones after a picture say that it is complete, so it gets its frame and its names.
    func said(_ words: String) {
        wordsCome(words)
        answer.words += words
        let wasComplete = answer.board.stage?.isComplete ?? true
        answer.board = answer.board.applying(.speech(words))
        if !wasComplete, answer.board.stage?.isComplete == true { showStage() }
    }

    /// A picture that nobody said a word about gets them at the end.
    func endStage() {
        guard let stage = answer.board.stage, !stage.isComplete else { return }
        answer.board = answer.board.finished()
        showStage()
    }

    private func showStage() {
        guard answer.closed == nil, answer.board.hasContent else { return }
        brings(nil)
        if let id = answer.boardID, boards.contains(where: { $0.id == id }) { look(at: id) }
    }

    /// The voice may be further by now, see `Speaker.place`. A step comes with its words, and so do a mark and what is on a board.
    func voiceMoved() {
        if let heard { motion.voiceReached(VoicePlace(letters: answer.queue.claudes(heard))) }
        tellBoards()
        if !answer.queue.isEmpty { goOn() }
        holdWords()
    }

    /// The steps of a stage wait for these words, in a film of it as well.
    func keepWords() {
        let changed = Set(answer.changed.map(\.id))
        boards = boards.map { $0.canMove && changed.contains($0.id) ? $0.saying(answer.words) : $0 }
    }

    /// A board has come, or has more on it now.
    /// - Parameters:
    ///   - old: The same board before that.
    ///   - isBack: It came from the shelf.
    func present(_ id: OpenBoard.ID, after old: OpenBoard?, isBack: Bool) {
        guard let board = boards.first(where: { $0.id == id }) else { return }
        if let scene = board.laidOut.scene { return play(scene, on: id, isBack ? .reopened : .arrived) }
        let (plane, known) = (board.board.math.plane, old?.board.math.plane)
        // A highlight on a plane moves nothing.
        guard board.laidOut.replayed != nil, plane.matrix != known?.matrix || plane.vectors != known?.vectors else { return }
        guard case .play = MotionChoice(.plane, .arrived, setting: motion.setting(), reducesMotion: false) else { return replace(board.resting(true)) }
        // Its end is there at once, as the finished picture of every other board is. With Reduce Motion that is all.
        replace(board.resting(true))
        guard !motion.reducesMotion(), answer.told[id] == nil else { return }  // or its words are still to come
        motion.planeArrives(id, seconds: Self.planeSeconds, begin: { [weak self] in self?.restPlane(id, false) }, end: { [weak self] in self?.restPlane(id) })
    }

    /// The words about a plane have come.
    /// - Parameters:
    ///   - isNew: It came with them, so its end is seen for a moment first.
    ///   - isAgain: It has moved before.
    func movePlane(_ id: OpenBoard.ID, isNew: Bool, isAgain: Bool) {
        guard case .play = MotionChoice(.plane, .arrived, setting: motion.setting(), reducesMotion: motion.reducesMotion()) else { return }
        if isNew {
            motion.planeArrives(id, seconds: Self.planeSeconds, begin: { [weak self] in self?.replayPlane(id, isAgain) }, end: { [weak self] in self?.restPlane(id) })
        } else {
            motion.planeBegins(id, seconds: Self.planeSeconds, begin: { replayPlane(id, isAgain) }, end: { [weak self] in self?.restPlane(id) })
        }
    }

    private func replayPlane(_ id: OpenBoard.ID, _ isAgain: Bool) {
        guard isAgain else { return restPlane(id, false) }
        guard let board = boards.first(where: { $0.id == id }), let plane = board.laidOut.replayed else { return }
        replace(board.showing(board.board, plane, paper: board.paper, in: board.frame).resting(false))
    }

    /// Boards went back to what they were before, and what plays a stage has to know. Nothing begins to move because of it.
    func showStagesAgain() {
        for board in boards {
            guard let scene = board.laidOut.scene, motion.player(for: board.id)?.scene != scene else { continue }
            play(scene, on: board.id, .none)
        }
    }

    /// The card of a board that has just come was made before there was anything that could play on it, so it is made once more.
    private func play(_ scene: StageScene, on id: OpenBoard.ID, _ occasion: MotionChoice.Occasion) {
        let isNew = motion.player(for: id) == nil
        motion.show(scene, for: id, occasion)
        if isNew { boards = boards }
    }

    private func startPlane(_ board: OpenBoard) {
        let id = board.id
        motion.planeBegins(id, seconds: Self.planeSeconds, begin: { replace(board.resting(false)) }, end: { [weak self] in self?.restPlane(id) })
    }

    private func restPlane(_ id: OpenBoard.ID, _ isAtRest: Bool = true) {
        if let board = boards.first(where: { $0.id == id }) { replace(board.resting(isAtRest)) }
    }

    // MARK: - When somebody asks

    /// Plays what moves on a board, from its start. That is then what "again" means. Nothing else on the paper changes.
    func playAgain(_ id: OpenBoard.ID) {
        guard motion.setting() != .never, let board = boards.first(where: { $0.id == id }) else { return }
        if let player = motion.player(for: id) {
            shownMotion = id
            return player.replay()
        }
        guard let plane = board.laidOut.replayed else { return }
        shownMotion = id
        startPlane(board.showing(board.board, plane, paper: board.paper, in: board.frame))
    }

    /// A click on the paper ends what moves there, and plays it again when nothing does. On a board that stands still it asks about what is there.
    /// - Parameter place: In points from the top left corner of the paper.
    func clicked(_ id: OpenBoard.ID, at place: CGPoint? = nil) {
        if let place, askAboutPart(of: id, at: place) { return }
        if let player = motion.player(for: id) {
            player.click()
            return noteMotion(on: id)
        }
        if !motion.end(id) { playAgain(id) }
    }

    /// The way to a picture that somebody wants to see move. Returns false when that is no way at all. The picture stays as it is.
    func take(_ steps: [StageCommand], for id: OpenBoard.ID) -> Bool {
        guard let board = boards.first(where: { $0.id == id }), let stage = board.board.stage?.taking(stepsFrom: steps), stage.hasNewSteps else { return false }
        let scene = StageScene(stage, in: board.room.most)
        guard scene.length > 0 else { return false }
        let moving = board.showing(LiveVisual(stage: stage), .stage(scene), paper: board.paper, in: board.frame)
        replace(moving)
        if answer.boardID == id { answer.board = moving.board }
        motion.show(scene, for: id, .none)
        onKeep?([moving])
        return true
    }

    /// Movement was turned on or off in the panel.
    func motionChanged() {
        motion.settingChanged()
        boards = boards  // the cards get their button, or lose it
    }

    /// Where the line with the buttons is under each picture that can move, on the desktop.
    func controls(on boards: [OpenBoard]) -> [CGRect] {
        guard motion.setting() != .never else { return [] }
        return boards.compactMap { board in
            guard board.laidOut.motion?.isOffered == true, let strip = board.laidOut.scene?.strip else { return nil }
            let paper = board.sheet
            return CGRect(x: paper.minX + strip.minX, y: paper.maxY - strip.maxY, width: strip.width, height: strip.height)
        }
    }

    /// Whoever clicks on what moves means that board from then on.
    func noteMotion(on id: OpenBoard.ID) {
        if boards.first(where: { $0.id == id })?.laidOut.motion?.isOffered == true { shownMotion = id }
    }

    /// The board that somebody means who wants to see it move: the one that was circled or is under the pointer, or else the one that moved
    /// or was shown last.
    func moving(_ pointedAt: OpenBoard?) -> OpenBoard? {
        [pointedAt, boards.first { $0.id == shownMotion }, boards.first { $0.id == answer.drawnID }].compactMap { $0 }.first(where: \.canMove)
    }
}

extension Drawings {
    /// The board that moves or is paused now, or else the newest one that can move.
    var movedLast: OpenBoard? {
        boards.first { $0.id == motion.openID } ?? boards.last { $0.laidOut.motion?.isOffered == true } ?? boards.last(where: \.canMove)
    }
}

extension OpenBoard {
    /// Whether something on it can move, also if Claude has to say first how.
    var canMove: Bool { laidOut.scene != nil || laidOut.replayed != nil }
}
