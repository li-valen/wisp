import Foundation
import WispCanvas

/// The marks on the screens. They belong to the pictures that they were measured in, so they go soon after the voice. Only those of
/// a check of a proof stay longer, while the person thinks about them.
extension Drawings {
    /// Nothing is drawn on a screen that does not exist, or that was unplugged or moved since the picture.
    /// - Parameter isControl: It is right on a button or a row, see `fitted(to:on:)`.
    func mark(_ command: DrawCommand, onScreen number: Int, isControl: Bool = false) {
        guard let screen = screens.first(where: { $0.id == number }),
              displays().contains(where: { $0.frame == screen.displayFrame }), let area = screen.area(of: command),
              !screen.lostGround.contains(where: { $0.contains(CGPoint(x: area.midX, y: area.midY)) }) else { return }
        let taken = screen.marks.isEmpty ? keeper.room(on: screen.displayFrame) : screen.taken
        let isFixed = command.isFixed(on: screen, by: keeper.fit())
        let cue = isTold ? MarkCue(sentence: answer.queue.letters) : nil
        screens = screens.map { $0.id == number ? $0.adding(command, isFixed: isFixed, isControl: isControl, cue: cue).avoiding(taken) : $0 }
        keeper.drew(on: screens, isTold: !answer.marksStay)
        answer.hasDrawn = true
        handover.show(command, at: area)
        lookAway()
        makeWay()
        if isTold { return queue(.mark(screen.layer, screen.marks.count)) }
        onMark?(CGPoint(x: area.midX, y: area.midY))
    }

    // MARK: - How long they stay

    /// Call this when the voice is done, which can be long after the answer arrived.
    func voiceEnded() {
        hiding?.cancel()
        tellTheRest()
        offerToDoIt()
        guard screens.hasMarks || keeper.pointed != nil else { return }
        hiding = Task { [weak self, clock, marksStay = answer.marksStay] in
            // This only fails when it was cancelled, because a new answer draws now. Sleeping can end normally after that.
            do {
                try await clock.sleep(for: Layout.linger)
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
        if answer.marksStay || !keeper.followsAll(screens) { removeMarks() }
    }

    /// The text has moved from under the marks that stay on this screen, and a gap must not be shown at another line.
    func scrolled(at place: CGPoint) {
        keeper.scrolled(at: place)
        let left = screens.cleared(at: place)
        if answer.marksStay, left != screens { screens = left }
    }

    /// Another app probably covers what is marked. What the answer still marks from here on stays no longer than usual.
    func appActivated(_ app: pid_t) {
        handover.appActivated(app)
        guard answer.marksStay, let marked = answer.app, app != marked else { return answer.app = app }
        removeMarks()
        answer.marksStay = false
    }
}
