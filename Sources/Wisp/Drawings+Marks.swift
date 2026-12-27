import Foundation
import WispCanvas

/// The marks on the screens. They belong to the pictures that they were measured in, so they go soon after the voice. Only those of
/// a check of a proof stay longer, while the person thinks about them.
extension Drawings {
    /// Nothing is drawn on a screen that does not exist, or that was unplugged or moved since the picture.
    func mark(_ command: DrawCommand, onScreen number: Int) {
        guard let screen = screens.first(where: { $0.id == number }),
              displays().contains(where: { $0.frame == screen.displayFrame }), let area = screen.area(of: command) else { return }
        screens = screens.map { $0.id == number ? $0.adding(command) : $0 }
        answer.hasDrawn = true
        handover.show(command, at: area)
        lookAway()
        makeWay()
        onMark?(CGPoint(x: area.midX, y: area.midY))
    }

    /// Finds out where there is something to read. That takes some 20 ms, so it happens off the main thread and before Claude
    /// answers. Marks that are there already keep the shape they have.
    func readPicture(of screen: DrawnScreen) {
        guard screen.texture == nil, answer.pictures.indices.contains(screen.id - 1) else { return }
        let (jpeg, size, owner) = (answer.pictures[screen.id - 1].image.jpeg, screen.displayFrame.size, answer.id)
        Task { [weak self] in
            let texture = await Task.detached(priority: .userInitiated) { ScreenTexture(data: jpeg, size: size) }.value
            guard let self, self.answer.id == owner, self.answer.isRunning else { return }
            self.screens = self.screens.map { $0.id == screen.id && $0.marks.isEmpty ? $0.with(texture: texture) : $0 }
        }
    }

    // MARK: - How long they stay

    /// Call this when the voice is done, which can be long after the answer arrived.
    func voiceEnded() {
        hiding?.cancel()
        offerToDoIt()
        guard screens.hasMarks else { return }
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
        guard screens.hasMarks else { return }
        marksWentAt = .now
        screens = screens.map { $0.cleared() }
        dropTextures()
    }

    /// What was made of the pictures takes some 6 MB for each display. Once the answer is over, only labels that are shown still need it.
    func dropTextures() {
        guard !answer.isRunning, screens.contains(where: { $0.marks.isEmpty && $0.texture != nil }) else { return }
        screens = screens.map { $0.marks.isEmpty ? $0.with(texture: nil) : $0 }
    }

    /// Whether there are marks that stay until the person did something with them.
    var hasLastingMarks: Bool { hasLastingMarks(on: screens) }
    func hasLastingMarks(on screens: [DrawnScreen]) -> Bool { answer.marksStay && screens.hasMarks }

    /// Whether there is a mark, or was one until a moment ago. Asking takes them away, and what was asked is only known some seconds later.
    var hadMarks: Bool { screens.hasMarks || marksWentAt.map { $0.duration(to: .now) < Layout.askingTime } ?? false }

    // MARK: - What moves away from under them

    /// Another desktop or full-screen app is in front, so the marks point at nothing any more.
    func desktopChanged() { removeMarks() }

    /// The text has moved from under the marks that stay on this screen, and a gap must not be shown at another line.
    func scrolled(at place: CGPoint) {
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
