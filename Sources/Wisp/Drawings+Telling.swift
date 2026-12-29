import Foundation
import WispCanvas
import WispCore
import WispVisuals

/// One mark for the companion to draw, on the desktop in AppKit global coordinates.
struct PenJob: Equatable {
    let pen: MarkPen
    /// Where it stands afterwards, and how far its tip leans clockwise from straight up.
    let rest: CGPoint
    let lean: Double
    /// The longest flight there, in seconds.
    let limit: TimeInterval
    /// The label that it has beside it then. Nil if there is none.
    var label: CGRect?

    func within(_ length: TimeInterval) -> PenJob { PenJob(pen: pen.within(length), rest: rest, lean: lean, limit: limit, label: label) }
}

/// Marks and points come when the voice says their words, one after the other, and each makes room for the next. With nobody who talks
/// along, all of them are there at once.
extension Drawings {
    /// How often it looks where the voice is, while something waits for it.
    private static let look: Duration = .milliseconds(40)
    /// A point has no stroke, and its label comes with the companion.
    static let pointTime: TimeInterval = 0.6

    /// Whether marks come with the voice.
    var isTold: Bool { voice != nil }

    /// How far it is with this answer, see `PenQueue.next(voice:at:)`. Nobody says a word of one for a guest, so nothing of that waits.
    var heard: Int? { isVoiceDone || aside != nil ? nil : voice.map { $0() - answer.voiceStart } }

    /// Whether marks stay beside those that come after them: while somebody thinks about them, or if no words tell which one is meant.
    var marksStayTogether: Bool { answer.marksStay || aside != nil }

    /// Whether a mark or a place comes in a moment, with the words that are being said now.
    var isAboutToShow: Bool { answer.queue.hasDue(voice: heard) }

    /// Whether the words that are there now have to wait for their mark, so that they come up beside it.
    var isBeforeMark: Bool { answer.queue.hasFirstDue(voice: heard) }
    func holdWords() { if holdsWords != isBeforeMark { holdsWords.toggle() } }

    /// Call it with each piece of the answer, before that is drawn.
    func tells(_ piece: VisualPiece) {
        if case let .speech(words) = piece { answer.queue.says(words) }
    }

    /// Wisp says something of its own in the middle of an answer. Call it before the voice gets that, or the marks after it would come too early.
    func hears(aside words: String) {
        if let given { answer.queue.hears(aside: words.letterCount, after: given() - answer.voiceStart) }
    }

    /// It is drawn when it is its turn, which can be now.
    func queue(_ kind: PenQueue.Job.Kind) {
        answer.queue.adds(kind)
        goOn()
    }

    /// The last words are out, so what was drawn behind them belongs to them.
    func wordsEnded() {
        guard isTold, let place = answer.queue.ends() else { return }
        let moved = answer.queue.waiting
        screens = screens.map { screen in
            moved.reduce(screen) { screen, job in
                guard job.place == place, case let .mark(layer, index) = job.kind, layer == screen.layer else { return screen }
                return screen.cued(index, with: place)
            }
        }
        goOn()
    }

    /// Everything was heard, or the voice has failed. What is left comes one after the other.
    func tellTheRest() {
        isVoiceDone = true
        tellBoards()
        goOn()
    }

    // MARK: - Somebody talks in the middle of it

    /// The answer waits, and may go on. What can be seen stays, and what moves on a board stands still. What the companion was only flying to comes again,
    /// and nothing else until then.
    func pause() {
        motion.hold()
        guard isTold else { return }
        isPaused = true
        following?.cancel()
        following = nil
        let now = now()
        if screens.contains(where: { $0.isDrawing(at: now) }) {
            // The companion flies home, so its line does not go on without it for long.
            screens = screens.map { $0.hurried(to: now.addingTimeInterval(PenQueue.Pace.stopping), at: now, keepsLabel: true) }
            onHurry?(PenQueue.Pace.stopping)
        } else if now < (answer.isPointing ? answer.arrival : answer.queue.freeAt), let job = answer.queue.takesBack() {
            if case let .mark(layer, index) = job.kind { screens = screens.map { $0.layer == layer ? $0.cued(index, with: job.place) : $0 } }
            (answer.rest, answer.isPointing) = (nil, false)
            keeper.leavesPoint()
            keeper.changed(to: screens)
        }
    }

    /// Nobody asked for anything else, so the rest comes with its words.
    func goesOn() {
        motion.letGo()
        guard isPaused else { return }
        isPaused = false
        tellBoards()
        goOn()
    }

    /// Returns once everything is drawn, and never while the answer waits: whoever goes on then would end it in the middle of a hold.
    func lastMarks() async throws {
        while isPaused || !answer.queue.isEmpty || now() < answer.queue.freeAt {
            try await Task.sleep(for: Self.look)
            try Task.checkCancellation()
        }
        letGoOfPictures()
    }

    /// The answer was stopped, or the screen changes. What nobody has seen yet never was there.
    func forgetTheRest() {
        following?.cancel()
        following = nil
        answer.queue.clears()
        let now = now(), left = screens.map { $0.stopped(at: now, within: PenQueue.Pace.stopping, keepsLabels: marksStayTogether) }
        guard left != screens else { return }
        screens = left
        onHurry?(PenQueue.Pace.stopping)
        keeper.changed(to: screens)
    }

    /// Does what is due now, and looks again and again for as long as something waits.
    func goOn() {
        guard isTold, !isPaused else { return }
        tellNext()
        guard following == nil, !answer.queue.isEmpty else { return }
        following = Task { [weak self] in
            while let self, !answer.queue.isEmpty {
                // Sleeping only fails when it was cancelled, and it can end normally although the cancellation came first.
                do { try await Task.sleep(for: Self.look) } catch { return }
                guard !Task.isCancelled else { return }
                tellNext()
            }
            self?.following = nil
        }
    }

    func tellNext() {
        guard !isPaused else { return }
        let now = now()
        switch answer.queue.next(voice: heard, at: now) {
        case .none, .wait: return
        case .hurry:
            let end = answer.queue.hurries(at: now)
            screens = screens.map { $0.hurried(to: end, at: now, keepsLabel: answer.marksStay) }
            onHurry?(end.timeIntervalSince(now))
        case let .begin(job, haste): if !isTooEarly(for: job) { begin(job, haste, at: now) }
        }
    }

    // MARK: - One after the other

    private func begin(_ job: PenQueue.Job, _ haste: PenQueue.Haste, at now: Date) {
        switch job.kind {
        case let .mark(layer, index):
            guard let sent = screens.first(where: { $0.layer == layer }), sent.left.contains(index) else { return answer.queue.skips(job) }  // it was taken away meanwhile
            let screen = aim(index, on: sent, at: job.place)
            // A highlighter without any words under it is left out, and the companion stays where it is.
            guard let area = screen.area(of: screen.marks[index]), let staging = screen.staging(of: index) else {
                screens = screens.map { $0.layer == layer ? $0.erasing([index]) : $0 }
                return answer.queue.skips(job)
            }
            willShow()
            answer.isPointing = false
            let span = span(of: staging, on: screen, haste, at: now)
            answer.queue.begins(job, until: span.end, hasLabel: staging.hasLabel)
            onInk?(max(0, span.start.timeIntervalSince(now)))
            makeRoom(for: job.place, drawing: (layer, index, span))
            keeper.changed(to: screens)  // Claude only hears of what was seen
            keeper.leavesPoint()
            onMark?(CGPoint(x: area.midX, y: area.midY))
        case let .point(sent): point(at: aim(sent, at: job.place), for: job, haste, at: now)
        case .wipe:
            answer.queue.begins(job, until: now)
            screens = screens.map { $0.erasing($0.seen) }
            keeper.changed(to: screens)
        }
    }

    private func point(at target: PointTarget, for job: PenQueue.Job, _ haste: PenQueue.Haste, at now: Date) {
        guard !isLost(target) else { return answer.queue.skips(job) }
        answer.rest = nil
        // While the companion is hidden, a mark takes its place and comes next, see `markPlace(_:at:)`.
        answer.queue.begins(job, until: marksPlaces ? now : now.addingTimeInterval(min(Self.pointTime, haste.flight * 2)), hasLabel: !marksPlaces)
        makeRoom(for: job.place)
        if !marksPlaces, let screen = screens.first(where: { $0.id == target.screen }) {
            let command = DrawCommand.point(at: CGPoint(x: target.x, y: target.y), label: target.label, screen: screen.id)
            keeper.pointed(at: command, on: screen, isTold: !answer.marksStay)
        }
        onPoint?(target)
    }

    /// When the pen draws it: as soon as the companion is there. It does not fly over another app that covers the mark now.
    private func span(of staging: MarkStaging, on screen: DrawnScreen, _ haste: PenQueue.Haste, at now: Date) -> InkSpan {
        let frame = screen.displayFrame
        func place(_ point: CGPoint) -> CGPoint { CGPoint(x: frame.minX + point.x, y: frame.maxY - point.y) }
        func area(_ rect: CGRect) -> CGRect { CGRect(origin: place(CGPoint(x: rect.minX, y: rect.maxY)), size: rect.size) }
        // A pen that only stands there has the companion where it rests.
        let way = staging.pen.mapped(place).within(haste.stroke), pen = staging.isStill ? way.mapped(PenHold.nib) : way
        answer.rest = area(staging.covers)
        makeWay()
        let job = PenJob(pen: pen, rest: place(staging.rest), lean: staging.lean, limit: haste.flight, label: staging.label.map(area))
        let flight = keeper.hidden.contains(screen.layer) ? 0 : onDraw?(job) ?? 0
        return InkSpan(start: now.addingTimeInterval(flight), length: pen.length)
    }

    /// What was marked before goes, unless both belong to the same words or build one picture. Only one label stands there at a time.
    private func makeRoom(for sentence: Int, drawing: (layer: UUID, index: Int, span: InkSpan)? = nil) {
        screens = screens.map { screen in
            let left = screen.makingRoom(for: sentence)
            guard let drawing, drawing.layer == screen.layer else { return left }
            return left.cued(drawing.index, with: sentence, pen: drawing.span)
        }
    }
}

// MARK: - The marks of one screen

extension DrawnScreen {
    /// The places of marks that can be seen, and of those that wait for the voice.
    var seen: Set<Int> { left.filter { cues.indices.contains($0) ? cues[$0].isSeen : true } }
    var waiting: Set<Int> { left.filter { cues.indices.contains($0) && cues[$0].pen == nil } }
    /// Whether something of it is drawn or being drawn, so that nothing may move any more.
    var isBegun: Bool { cues.isEmpty ? !marks.isEmpty : cues.contains { $0.pen != nil } }
    /// Whether the pen is on one of its lines, and not still on the way there.
    func isDrawing(at now: Date) -> Bool { cues.contains { cue in cue.pen.map { $0.start <= now && now < $0.end } ?? false } }
    /// Without the marks that have made room for others, and without those that never came. They are not shown any more, whoever holds it.
    var seenOnly: DrawnScreen { erasing(left.subtracting(seen)) }
    /// Only those that nobody has seen yet, on another layer.
    var waitingOnly: DrawnScreen {
        guard !waiting.isEmpty else { return cleared() }
        var next = erasing(left.subtracting(waiting))
        next.layer = UUID()
        return next
    }

    func cued(_ index: Int, with sentence: Int, pen: InkSpan? = nil) -> DrawnScreen {
        guard cues.indices.contains(index) else { return self }
        return with(cues: cues.enumerated().map { $0.offset == index ? $0.element.told(with: sentence, pen: pen) : $0.element })
    }

    func makingRoom(for sentence: Int) -> DrawnScreen {
        with(cues: zip(cues, marks).map { cue, mark in
            var next = cue
            guard cue.isSeen, !cue.stays else { return cue }
            next.hasLabel = false
            next.isGone = cue.sentence != sentence && !mark.buildsPicture
            return next
        })
    }

    /// The person begins to talk, and the companion flies home. What has not begun never comes, and a line does not go on without its pen.
    func stopped(at now: Date, within limit: TimeInterval, keepsLabels: Bool) -> DrawnScreen {
        let coming = left.filter { cues.indices.contains($0) && (cues[$0].pen.map { $0.start > now } ?? true) }
        return erasing(coming).with(labelsUntil: keepsLabels ? .distantFuture : now).hurried(to: now.addingTimeInterval(limit), at: now, keepsLabel: keepsLabels)
    }

    /// Labels that would come later do not come at all.
    private func with(labelsUntil end: Date) -> DrawnScreen {
        with(cues: cues.map { cue in
            var next = cue
            if let start = cue.labelStart, start > end { next.hasLabel = false }
            return next
        })
    }

    /// Its label would only flash up before the next one.
    func hurried(to end: Date, at now: Date, keepsLabel: Bool = false) -> DrawnScreen {
        with(cues: cues.map { cue in
            guard let pen = cue.pen, pen.end > now else { return cue }
            var next = cue
            (next.pen, next.hasLabel) = (pen.done(by: end, at: now), cue.hasLabel && keepsLabel)
            return next
        })
    }
}
