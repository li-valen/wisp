import CoreGraphics
import Foundation
import WispCanvas
import WispCore
import WispVisuals

/// What an answer has shown, noted while it is told, and shown once more when the person wants to hear it again. The same marks come in the same order, each with its
/// words. The page may look different by then, so each thing is looked for first (`MarkFinder`), and what is gone is not marked: its sentence is written on a board.
extension Drawings {
    /// The board for the sentences whose things cannot be found any more.
    static let titleForGone = "Not on the screen any more"

    // MARK: - Noting it

    /// What of an answer is noted. Nothing of one for a guest.
    var isNoted: Bool { aside == nil && isTold && !answer.isAgain }

    /// Call it when an answer begins that can be told again. Until something of it is here, the one before is what "again" means.
    func toldBegins(marksStay: Bool) {
        guard aside == nil else { return }
        toldBefore = toldBefore ?? told
        told = ToldAnswer()
        told.marksStay = marksStay
    }

    /// The answer is over. If nothing of it ever came, the one before counts once more.
    func toldEnds() {
        guard let before = toldBefore, aside == nil else { return }
        (told, toldBefore) = (before, nil)
    }

    /// The mark that is about to be drawn, or that somebody was still to hear of when the answer was stopped.
    func notes(_ index: Int, on screen: DrawnScreen, drawnBy job: PenJob? = nil) {
        guard isNoted, screen.marks.indices.contains(index) else { return }
        told.drew(.mark(screen.layer, index), as: noted(
            screen.marks[index], on: screen, isControl: screen.controls.contains(index), note: screen.notes[index]?.note, drawnBy: job
        ))
    }

    func notes(_ target: PointTarget, sent: PointTarget) {
        guard isNoted, let screen = screens.first(where: { $0.id == target.screen ?? 1 }) else { return }
        let command = DrawCommand.point(at: CGPoint(x: target.x, y: target.y), label: target.label, screen: screen.id)
        told.drew(.point(sent), as: noted(command, on: screen, isControl: true))
    }

    /// The answer is stopped. What waits was heard of already, or is about to be, and its words are known as well as ever they will be.
    func notesTheRest() {
        guard isNoted else { return }
        for job in answer.queue.waiting {
            switch job.kind {
            case let .mark(layer, index):
                if let screen = screens.first(where: { $0.layer == layer }), screen.left.contains(index) { notes(index, on: aimed(index, on: screen, at: job.place)) }
            case let .point(target): notes(aim(target, at: job.place), sent: target)
            case .wipe: break
            }
        }
    }

    private func noted(_ command: DrawCommand, on screen: DrawnScreen, isControl: Bool, note: ScreenNote? = nil, drawnBy job: PenJob? = nil) -> ToldAnswer.Mark {
        let reach = command.reach.map(screen.onDesktop) ?? .null, middle = CGPoint(x: reach.midX, y: reach.midY)
        return ToldAnswer.Mark(
            command: command, picture: screen.picture, display: screen.displayFrame, note: note, isControl: isControl,
            anchors: anchors(for: command, on: screen, reach, isControl: isControl), window: keeper.window(at: middle), job: job
        )
    }

    private func anchors(for command: DrawCommand, on screen: DrawnScreen, _ reach: CGRect, isControl: Bool) -> [ToldAnswer.Anchor] {
        if isControl, let (control, frame) = nameOf(CGPoint(x: reach.midX, y: reach.midY)) {
            return [ToldAnswer.Anchor(thing: .init(control: control), place: frame, isAround: true)]
        }
        guard let pixels = command.reach, let page = answer.reading.pages[screen.id] else { return [] }
        return page.moorings(for: pixels).map { ToldAnswer.Anchor(thing: .init(words: $0.text), place: screen.onDesktop($0.place)) }
    }

    // MARK: - Showing it again

    /// The same answer comes once more, over these pictures. They stay on this Mac.
    func beginsAgain(on pictures: [CapturedScreen], isDrawing: Bool) {
        hiding?.cancel()
        following?.cancel()
        (following, isVoiceDone, isPaused) = (nil, false, false)
        lookAway()
        removeMarks()
        screens = Self.screens(for: pictures)
        var next = answer.stopped
        (next.isDrawing, next.isStep, next.isAgain, next.isSearching, next.isRunning) = (isDrawing, false, true, true, true)
        (next.pictures, next.pointer, next.before, next.marksStay) = (pictures, pointer(), boards, told.marksStay)
        if told.marksStay { next.app = frontApp() }
        answer = next
        answer.voiceStart = given?() ?? 0
        marksTakeEscape = told.marksStay
        keeper.begins(with: pictures)
        readPictures()
    }

    /// Puts all of it in its order. Each mark waits until it is known where its thing is now.
    /// - Parameter hasSetOut: The companion is on its way to the first one already.
    /// - Returns: What there is to look for, with the places that they have among all that waits.
    func bringsAgain(_ told: ToldAnswer, hasSetOut: Bool) -> [Search] {
        var searches: [Search] = []
        for (index, piece) in told.pieces.enumerated() {
            switch piece {
            case let .words(words): tells(.speech(words))
            case let .shown(kind):
                if let mark = told.mark(of: kind) { searches += [Search(mark: mark, place: brings(mark), sentence: told.sentence(with: index))] }
            }
        }
        wordsEnded()
        // So it comes back if that is gone.
        if hasSetOut { answer.ahead = answer.ahead ?? searches.lazy.compactMap(\.place).first }
        return searches
    }

    /// One thing to look for.
    struct Search {
        let mark: ToldAnswer.Mark
        /// What it is in the queue. Nil if it is not there: its display is gone, or drawing is off.
        let place: PenQueue.Job.Kind?
        /// What is said with it.
        let sentence: String
    }

    /// Where it was before. With drawing off only what was pointed at comes.
    private func brings(_ mark: ToldAnswer.Mark) -> PenQueue.Job.Kind? {
        guard let screen = screens.first(where: { $0.displayFrame == mark.display }), displays().contains(where: { $0.frame == mark.display }),
              let command = mark.onto(screen, by: .zero) else { return nil }
        if case let .point(at, label, id) = command {
            guard !marksPlaces else { return bringsPlace(command, on: screen) }
            let target = PointTarget(x: at.x, y: at.y, label: label, screen: id)
            answer.hasPointed = true
            queue(.point(target))
            return .point(target)
        }
        guard answer.isDrawing || marksPlaces else { return nil }
        put(command, on: screen, isControl: mark.isControl, as: mark.note.map { ScreenNote($0.kind, command.reach ?? $0.area, label: $0.label, screen: screen.id) })
        answer.hasDrawn = true
        queue(.mark(screen.layer, screen.marks.count))
        return .mark(screen.layer, screen.marks.count)
    }

    /// While the companion is hidden, the pen marks the place that it would point at.
    private func bringsPlace(_ point: DrawCommand, on screen: DrawnScreen) -> PenQueue.Job.Kind {
        let (mark, isControl) = screen.marking(point, by: keeper.fit())
        put(mark, on: screen, isControl: isControl)
        queue(.mark(screen.layer, screen.marks.count))
        return .mark(screen.layer, screen.marks.count)
    }

    /// It is known now where all of these are, in the same order.
    func found(_ searches: [Search], at places: [ToldAnswer.Whereabouts]) {
        var (seen, gone) = (Set<String>(), [String]())
        for (search, place) in zip(searches, places) {
            let screen = screens.first { $0.displayFrame == search.mark.display }
            if let kind = search.place, let screen, let command = search.mark.moved(to: place, on: screen) {
                moves(kind, to: command, on: screen)
                seen.insert(search.sentence)
            } else {
                if let kind = search.place { drops(kind) }
                if !gone.contains(search.sentence) { gone += [search.sentence] }
            }
        }
        answer.isSearching = false
        writes(gone.filter { !seen.contains($0) })
        goOn()
    }

    private func moves(_ kind: PenQueue.Job.Kind, to command: DrawCommand, on screen: DrawnScreen) {
        switch kind {
        case let .mark(layer, index):
            if screen.layer == layer, screen.left.contains(index) { screens = screens.map { $0.layer == layer ? $0.replacing(index, with: command) : $0 } }
        case .point:
            guard case let .point(at, label, id) = command else { return }
            let next = PenQueue.Job.Kind.point(PointTarget(x: at.x, y: at.y, label: label, screen: id))
            answer.queue.aims(kind, at: next)
            if answer.ahead == kind { answer.ahead = next }  // it is on its way there
        case .wipe: break
        }
    }

    private func drops(_ kind: PenQueue.Job.Kind) {
        if case let .mark(layer, index) = kind { screens = screens.map { $0.layer == layer ? $0.erasing([index]) : $0 } }
        answer.queue.drops { $0.kind == kind }
        comesBack()
    }

    /// They are read where the thing cannot be seen.
    private func writes(_ sentences: [String]) {
        let lines = sentences.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        guard !lines.isEmpty, answer.isDrawing else { return }
        draw(.board(kind: .text, title: Self.titleForGone))
        draw(.text(lines.map { TextLine(.paragraph, $0) }, number: nil))
        settleBoard()
    }

    /// The board that the last answer has drawn, if the person has closed it since.
    func bringsLostBoard() {
        guard aside == nil, let id = answer.closedID, !boards.contains(where: { $0.id == id }), answer.board.hasContent else { return }
        open(answer.board, id: id, isPinned: false, lostLines: answer.lostLines)
        (answer.boardID, answer.closedID, answer.closed) = (id, nil, nil)
    }

    /// All of it is told. Nothing of it goes to the shelf: it is on there already, or was only said.
    func endsAgain() {
        (answer.pictures, answer.isRunning, answer.changed) = ([], false, [])
        keeper.changed(to: screens)
        letGoOfPictures()
    }
}
