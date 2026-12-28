import CoreGraphics
import WispCanvas
import WispCore

/// Marks that the person keeps or takes away, and the ones that go because what is under them has moved.
extension Drawings {
    /// All that is marked now, by whichever answer.
    var allMarked: [DrawnScreen] { keeper.kept.filter(\.isInSight).map(\.screen) + screens }
    /// Whether the last answer still shows something, a place that the companion pointed at included.
    var hasNewMarks: Bool { screens.contains(where: keeper.canSee) || keeper.pointed != nil }
    var hasAnyMarks: Bool { hasNewMarks || keeper.isShowing }

    /// What the last answer shows stays until the person takes it away. What was only pointed at gets a ring. Returns false if there is
    /// nothing, and true again if it was kept a moment ago.
    func keepMarks() -> Bool {
        guard hasNewMarks else { return keeper.hasJustKept }
        hiding?.cancel()
        handover.takeAway()
        keeper.keep(screens + [ringForPoint()].compactMap { $0 })
        keeper.stopPointing()
        screens = screens.map { $0.cleared() }
        dropTextures()
        (answer.marksStay, marksTakeEscape) = (false, false)
        return true
    }

    /// Nil if there is a mark at that place already.
    private func ringForPoint() -> DrawnScreen? {
        guard let ring = keeper.pointed, let place = ring.middles.first else { return nil }
        let beside = screens.filter { $0.hasMarks && $0.displayFrame == ring.displayFrame }
        let isMarked = beside.flatMap(\.markedAreas).contains { $0.insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom).contains(place) }
        return isMarked ? nil : ring.avoiding(keeper.room(on: ring.displayFrame) + beside.flatMap(\.room))
    }

    // MARK: - Taking away

    /// The person wants none of them any more.
    func wipeMarks() {
        let wereUp = hasNewMarks
        removeMarks()
        keeper.wipe(isWithLast: wereUp)
    }

    /// The newest that can be seen: what the last answer marked, or else what was kept last.
    func wipeNewest() {
        guard hasNewMarks else { return keeper.wipeNewest() }
        removeMarks()
        keeper.wiped()
    }

    /// The board that the last answer drew on, if it is still open and may be closed.
    var lastLooseBoard: OpenBoard? { boards.first { $0.id == answer.drawnID && !$0.isPinned } }

    func closeLooseBoards() { boards.filter { !$0.isPinned }.forEach { close($0.id) } }

    // MARK: - The windows

    /// Call it with all windows on the screens while something is marked.
    func looked(at windows: [DeskWindow]) {
        let next = keeper.look(at: windows, under: screens)
        guard next != screens else { return }
        screens = next
        keeper.changed(to: next)
        if !screens.hasMarks { removeMarks() }
    }
}
