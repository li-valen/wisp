import CoreGraphics
import WispCanvas
import WispCore

/// Marks that the person keeps or takes away, and the ones that go because what is under them has moved.
extension Drawings {
    /// All that is marked now, by whichever answer.
    var allMarked: [DrawnScreen] { keeper.kept.filter(\.isInSight).map(\.screen) + screens }
    /// Whether marks of the last answer can be seen.
    var hasNewMarks: Bool { screens.contains(where: keeper.canSee) }
    var hasAnyMarks: Bool { hasNewMarks || keeper.isShowing }
    /// What the companion pointed at is gone soon, so it can be kept, but there is nothing to clear: "clear that" then means the field there.
    var isOnlyPointing: Bool { !hasNewMarks && keeper.pointed != nil }

    /// What the last answer shows stays until the person takes it away. What was only pointed at is marked for that. Returns false if there is
    /// nothing, and true again if it was kept a moment ago.
    func keepMarks() -> Bool {
        let staying = screens.map(\.seenOnly.withoutSpotlights)
        guard hasNewMarks ? staying.hasMarks : isOnlyPointing else { return keeper.hasJustKept }
        hiding?.cancel()
        handover.takeAway()
        keeper.keep(staying + [markForPoint()].compactMap { $0 })
        keeper.stopPointing()
        dropSeen()
        letGoOfPictures()
        (answer.marksStay, marksTakeEscape) = (false, false)
        return true
    }

    /// Nil if there is a mark at that place already.
    private func markForPoint() -> DrawnScreen? {
        guard let point = keeper.pointed, let place = point.middles.first else { return nil }
        let beside = screens.map(\.seenOnly).filter { $0.hasMarks && $0.displayFrame == point.displayFrame }
        let isMarked = beside.flatMap(\.markedAreas).contains { $0.insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom).contains(place) }
        return isMarked ? nil : point.avoiding(keeper.room(on: point.displayFrame) + beside.flatMap(\.room))
    }

    /// The words of a question are known now, and nobody wanted to keep the marks. Taking a single one away leaves the others.
    func wordsAreKnown() {
        if !hasErasedOne { removeMarks() }
        hasErasedOne = false
    }

    // MARK: - Taking away

    /// The person wants none of them any more.
    func wipeMarks() {
        let wereUp = hasNewMarks
        changesMarks { $0.map { $0.cleared() } }
        removeMarks()
        keeper.wipe(isWithLast: wereUp)
    }

    /// The newest that can be seen: what the last answer marked, or else what was kept last.
    func wipeNewest() {
        guard hasNewMarks else { return keeper.wipeNewest() }
        handover.takeAway()
        keeper.stopPointing()
        keeper.wiped()
        dropSeen()
        letGoOfPictures()
    }

    /// What was seen goes, or is kept from now on. What still waits for its words comes with them all the same, on a layer of its own: beside a task the answer
    /// goes on.
    private func dropSeen() {
        let next = screens.map(\.waitingOnly).map { $0.hasMarks ? $0.avoiding(keeper.room(on: $0.displayFrame)) : $0 }
        for (old, new) in zip(screens, next) where new.hasMarks {
            answer.queue.moves(from: old.layer, to: new.layer)
            told.moves(from: old.layer, to: new.layer)
            answer.layers.insert(new.layer)
        }
        changesMarks { _ in next }
        if next.hasMarks { keeper.drew(on: next, isTold: !answer.marksStay) }
    }

    private typealias NamedMark = (screen: DrawnScreen, place: Int, name: MarkName)
    /// Every mark that can be seen, the newest first.
    private var named: [NamedMark] {
        let seen = screens.filter(keeper.canSee) + keeper.kept.filter { $0.isInSight && !$0.isGuides }.map(\.screen).reversed()
        return seen.flatMap { screen in
            screen.seen.sorted(by: >).compactMap { place in screen.marks[place].name.map { (screen, place, $0) } }
        }
    }

    /// Whether these words may be, or become, a wish about the marks that can be seen.
    func mayMeanMarks(_ soFar: String) -> Bool {
        (hasAnyMarks || isOnlyPointing) && MarkWords.mayBecomeWish(soFar, among: named.map(\.name))
    }

    /// "Clear the Share ring". Returns false if no such mark can be seen. The others stay as they are.
    func eraseMark(namedIn sentence: String) -> Bool {
        let named = named
        guard let index = MarkWords.erased(by: sentence, among: named.map(\.name)) else { return false }
        let (screen, place) = (named[index].screen, named[index].place)
        keeper.erase { $0.screen.layer == screen.layer ? [place] : [] }
        if screens.contains(where: { $0.layer == screen.layer }) {
            changesMarks { $0.map { $0.layer == screen.layer ? $0.erasing([place]) : $0 } }
            keeper.changed(to: screens)
        }
        hasErasedOne = true
        return true
    }

    /// The board that the last answer drew on, if it is still open and may be closed.
    var lastLooseBoard: OpenBoard? { boards.first { $0.id == answer.drawnID && !$0.isPinned } }

    func closeLooseBoards() { boards.filter { !$0.isPinned }.forEach { close($0.id) } }

    // MARK: - The windows

    /// Call it with all windows on the screens while something is marked.
    func looked(at windows: [DeskWindow]) {
        let wereSeen = hasNewMarks
        let next = keeper.look(at: windows, under: screens)
        defer {
            if wereSeen, !hasNewMarks { onCovered?() }
            onLook(windows)
        }
        guard next != screens else { return }
        screens = next
        keeper.changed(to: next)
        if !screens.hasMarks { removeMarks() }
    }
}
