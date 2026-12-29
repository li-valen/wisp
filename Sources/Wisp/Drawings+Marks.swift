import Foundation
import WispCanvas
import WispCore
import WispVisuals

/// The marks on the screens. They belong to the pictures that they were measured in, so they go soon after the voice. Only those of
/// a check of a proof stay longer, while the person thinks about them.
extension Drawings {
    /// Nothing is drawn on a screen that does not exist, or that was unplugged or moved since the picture.
    /// - Parameters:
    ///   - isControl: It is right on a button or a row, see `fitted(to:on:)`.
    ///   - note: What it is, if it is more than a line.
    func mark(_ command: DrawCommand, onScreen number: Int, isControl: Bool = false, as note: ScreenNote? = nil) {
        guard !answer.isBlind else { return }
        takeScreens()
        guard let screen = screens.first(where: { $0.id == number }),
              displays().contains(where: { $0.frame == screen.displayFrame }), let area = screen.area(of: command),
              !screen.lostGround.contains(where: { $0.contains(CGPoint(x: area.midX, y: area.midY)) }) else { return }
        put(command, on: screen, isControl: isControl, as: note)
        answer.hasDrawn = true
        handover.show(command, at: area)
        lookAway()
        makeWay()
        comes(screen.marks.count, on: screen, at: CGPoint(x: area.midX, y: area.midY))
    }

    /// The mark that was just put at this place in the list comes with its words, or is there already if nobody talks along.
    func comes(_ index: Int, on screen: DrawnScreen, at middle: CGPoint) {
        if isTold { queue(.mark(screen.layer, index)) } else { onMark?(middle) }
    }

    /// Adds it to the marks of this answer, clear of those that are kept.
    /// - Parameter sentence: What it belongs to, if that is not what is said next.
    func put(_ command: DrawCommand, on screen: DrawnScreen, isControl: Bool = false, with sentence: Int? = nil, as note: ScreenNote? = nil) {
        if !isTold { showsNow() }
        answer.layers.insert(screen.layer)
        let taken = screen.marks.isEmpty ? keeper.room(on: screen.displayFrame) : screen.taken
        let isFixed = command.isFixed(on: screen, by: keeper.fit())
        let cue = isTold ? MarkCue(sentence: sentence ?? answer.queue.letters, stays: marksStayTogether) : nil
        let drawn = note.map { DrawnNote(note: $0, sent: now()) }
        screens = screens.map { $0.id == screen.id ? $0.adding(command, isFixed: isFixed, isControl: isControl, cue: cue, note: drawn).avoiding(taken) : $0 }
        keeper.drew(on: screens, isTold: !answer.marksStay)
        if note != nil { workOut(screen.marks.count, on: screen.id) }
    }

    // MARK: - How long they stay

    /// Call this when the voice is done, which can be long after the answer arrived.
    func voiceEnded() {
        hiding?.cancel()
        tellTheRest()
        motion.voiceEnded()
        keepGuideMark()
        offerToDoIt()
        guard screens.hasMarks || keeper.pointed != nil else { return }
        hiding = Task { [weak self, clock, marksStay = answer.marksStay] in
            // This only fails when it was cancelled, because a new answer draws now. Sleeping can end normally after that.
            do {
                let isDark = self?.isDark == true
                if isDark {
                    try await clock.sleep(for: Layout.afterglow)
                    try Task.checkCancellation()
                    self?.lightUp()
                }
                try await clock.sleep(for: Layout.linger - (isDark ? Layout.afterglow : .zero))
                try Task.checkCancellation()
                self?.marksTakeEscape = false
                if marksStay { try await clock.sleep(for: Layout.thinkingTime) }
                try Task.checkCancellation()
            } catch { return }
            self?.removeMarks()
        }
    }

    func removeMarks() {
        handover.takeAway()
        keeper.stopPointing()
        guard screens.hasMarks else { return }
        screens = screens.map { $0.cleared() }
        letGoOfPictures()
    }

    /// Whether there are marks that stay until the person did something with them.
    var hasLastingMarks: Bool { hasLastingMarks(on: screens) }
    func hasLastingMarks(on screens: [DrawnScreen]) -> Bool { answer.marksStay && screens.hasMarks }

    // MARK: - What moves away from under them

    /// Another desktop or full-screen app is in front. Marks go out of sight with their windows if those are known, and come back with them.
    /// Those of a check do not, and neither does the slip of a handover.
    func desktopChanged() {
        handover.takeAway()
        if answer.marksStay || !keeper.followsAll(screens) { goesAway() }
    }

    /// All that is marked is out of sight at once, in the middle of an answer as well.
    private func goesAway() {
        changesMarks { $0.map { $0.cleared() } }
        removeMarks()
    }

    /// Something was scrolled by hand. What is marked in that window is somewhere else now, and so is all that the answer would still show there:
    /// Claude has measured it in the picture. A button in a toolbar has not moved. In a check of a proof everything on that screen goes.
    func scrolled(at place: CGPoint) {
        keeper.scrolled(at: place)
        defer { onScroll() }
        guard !answer.marksStay else { return changesMarks { $0.cleared(at: place) } }
        changesMarks { screens in
            screens.map { screen in
                let moved = zip(screen.marks.indices, screen.middles).filter { keeper.hasScrolled($1, by: place, on: screen.displayFrame) }.map(\.0)
                let ground = answer.isRunning ? keeper.ground(under: place, on: screen.displayFrame) : nil
                return screen.erasing(Set(moved).subtracting(screen.fixed)).losing(ground.map { screen.lostGround.contains($0) ? [] : [$0] } ?? [])
            }
        }
        keeper.changed(to: screens)
        answer.queue.drops { job in
            switch job.kind {
            case let .mark(layer, index): return !screens.contains { $0.layer == layer && $0.left.contains(index) }
            case let .point(target): return spot(of: target).map { keeper.hasScrolled($0, by: place, on: $1) } ?? false
            case .wipe: return false
            }
        }
        comesBack()
    }

    /// Where a place that the companion is to point at was in the pictures, and on which display.
    func spot(of target: PointTarget) -> (CGPoint, CGRect)? {
        guard let screen = screens.first(where: { $0.id == target.screen ?? 1 }) else { return nil }
        let area = screen.area(of: .point(at: CGPoint(x: target.x, y: target.y), label: target.label, screen: screen.id))
        return area.map { (CGPoint(x: $0.midX, y: $0.midY), screen.displayFrame) }
    }

    /// Whether nobody would find there any more what this place is about.
    func isLost(_ target: PointTarget) -> Bool {
        guard let (spot, _) = spot(of: target) else { return false }
        return keeper.hasLost(spot) || screens.contains { $0.lostGround.contains { $0.contains(spot) } }
    }

    /// Other marks than before, because something has changed under them. The companion does not stay beside something that cannot be seen any more.
    func changesMarks(_ change: ([DrawnScreen]) -> [DrawnScreen]) {
        let (wereSeen, next) = (hasNewMarks, change(screens))
        if next != screens { screens = next }
        guard wereSeen, !hasNewMarks else { return }
        answer.rest = nil
        onCovered?()
    }

    /// Another app probably covers what is marked. What the answer still marks from here on stays no longer than usual.
    func appActivated(_ app: pid_t) {
        // Wisp has only borrowed the front, and gives it back.
        guard !isLending else { return }
        handover.appActivated(app)
        guard answer.marksStay, let marked = answer.app, app != marked else { return answer.app = app }
        goesAway()
        answer.marksStay = false
    }
}
