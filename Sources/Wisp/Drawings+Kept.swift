import CoreGraphics
import WispCore

/// Marks that the person keeps, and the ones that go because what is under them has moved.
extension Drawings {
    /// All that is marked now, by whichever answer.
    var allMarked: [DrawnScreen] { keeper.kept.filter(\.isInSight).map(\.screen) + screens }
    var hasAnyMarks: Bool { screens.hasMarks || keeper.isShowing }

    /// The marks of the last answer stay until the person takes them away. Returns false if there are none.
    func keepMarks() -> Bool {
        guard screens.hasMarks else { return keeper.isShowing }
        hiding?.cancel()
        handover.takeAway()
        keeper.keep(screens)
        screens = screens.map { $0.cleared() }
        dropTextures()
        (answer.marksStay, marksTakeEscape) = (false, false)
        return true
    }

    /// The person wants none of them any more.
    func wipeMarks() {
        let wereUp = screens.hasMarks
        removeMarks()
        keeper.wipe(isWithLast: wereUp)
    }

    /// The board that the last answer drew on, if it is still open and may be closed.
    var lastLooseBoard: OpenBoard? { boards.first { $0.id == answer.drawnID && !$0.isPinned } }

    func closeLooseBoards() { boards.filter { !$0.isPinned }.forEach { close($0.id) } }

    /// Call it with all windows on the screens while something is marked.
    func looked(at windows: [DeskWindow]) {
        let lost = keeper.look(at: windows, under: screens)
        guard !lost.isEmpty else { return }
        screens = screens.map { screen in lost[screen.layer].map(screen.without) ?? screen }
        keeper.forget()
        if !screens.hasMarks { removeMarks() }
    }
}
