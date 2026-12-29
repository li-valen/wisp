import CoreGraphics
import Foundation
import WispCanvas
import WispCore

/// What becomes of marks when something under them moves: a page that is scrolled, a window that is moved, covered or closed, a step of Wisp's own.
extension MarkKeeper {
    // MARK: - What moves under an answer

    /// What a scroll at this place moves of what is in the pictures: a window, or all of the display as long as nobody knows the windows. Nil if
    /// that is a window that has only come since.
    func ground(under place: CGPoint, on display: CGRect) -> CGRect? {
        guard let pictured, !pictured.isEmpty else { return NSMouseInRect(place, display, false) ? display : nil }
        return pictured.first { MarkFooting().standing(on: [CGPoint(x: $0.frame.midX, y: $0.frame.midY)], in: [$0]).isUnder(place, in: latest.isEmpty ? pictured : latest) }?.frame
    }

    /// Whether that has moved what is at this spot.
    func hasScrolled(_ spot: CGPoint, by place: CGPoint, on display: CGRect) -> Bool {
        guard let pictured, !pictured.isEmpty else { return NSMouseInRect(place, display, false) }
        return MarkFooting().standing(on: [spot], in: pictured).isUnder(place, in: latest.isEmpty ? pictured : latest)
    }

    /// Whether the window that was at this spot in the pictures cannot be seen there any more.
    func hasLost(_ spot: CGPoint) -> Bool {
        guard hasLooked, let pictured else { return false }
        return MarkFooting().standing(on: [spot], in: pictured).states(in: latest) != [.inSight] || turned.contains { stands(spot, in: $0) }
    }

    /// Whether anybody knows which windows were in the pictures.
    var knowsWindows: Bool { pictured?.isEmpty == false }

    /// The window that this spot was in.
    func window(at spot: CGPoint) -> DeskWindow? { pictured.flatMap { MarkFooting().standing(on: [spot], in: $0).window(of: 0) } }

    /// Whether this spot in the pictures was in that window.
    func stands(_ spot: CGPoint, in window: UInt32) -> Bool { pictured.map { MarkFooting().standing(on: [spot], in: $0).window(of: 0)?.number == window } ?? false }

    /// The marks on this screen that stand in that window, but for those on something that stays where it is.
    func marks(on screen: DrawnScreen, in window: UInt32) -> Set<Int> {
        guard let pictured else { return [] }
        let footing = MarkFooting().standing(on: screen.middles, in: pictured)
        return screen.left.filter { footing.window(of: $0)?.number == window && !screen.fixed.contains($0) }
    }

    /// Something is pressed in this window that need not change the page.
    func follows(_ window: UInt32) { if followed[window] == nil { followed[window] = latest.first { $0.number == window }?.title } }

    /// Those that show another page than before the step.
    private var turned: Set<UInt32> {
        Set(latest.filter { window in followed[window.number].map { !MarkFooting.showsSame($0, window.title ?? $0) } ?? false }.map(\.number))
    }

    // MARK: - What moves under kept marks

    /// Something was scrolled in the window at this place, so what is marked there is somewhere else. A button in a toolbar is not.
    func scrolled(at place: CGPoint) {
        erase { marks in
            let footing = footings[marks.screen.layer]
            let isHere = footing.flatMap { $0.windows.isEmpty ? nil : $0.isUnder(place, in: latest) } ?? NSMouseInRect(place, marks.screen.displayFrame, false)
            return isHere ? marks.screen.left.subtracting(marks.screen.fixed) : []
        }
    }

    /// Wisp itself is about to change what is in this window, or in the one in front.
    func stepped(in window: UInt32?) {
        guard let number = window ?? latest.first(where: \.isOnScreen)?.number else { return }
        erase { marks in
            // Those that belong to another page of the window in front are not touched.
            guard marks.isInSight || window != nil, let footing = footings[marks.screen.layer] else { return [] }
            return marks.screen.left.filter { footing.window(of: $0)?.number == number && !marks.screen.fixed.contains($0) }
        }
    }

    func displaysChanged(to frames: [CGRect]) {
        if let pointed, !frames.contains(pointed.displayFrame) { self.pointed = nil }
        erase { frames.contains($0.screen.displayFrame) ? [] : $0.screen.left }
    }

    // MARK: - The windows under them

    /// The windows whose marks are up. Those are also looked for when they are not on the screen.
    var windows: Set<UInt32> { Set(footings.values.flatMap(\.windows).map(\.number) + [guidesWindow].compactMap { $0 }) }

    /// Whether a look at the windows will say what becomes of all marks on these.
    func followsAll(_ screens: [DrawnScreen]) -> Bool {
        screens.hasMarks && !screens.contains { $0.hasMarks && footings[$0.layer]?.hasAllWindows != true }
    }

    func stand(_ screens: [DrawnScreen], on windows: [DeskWindow]) {
        footings = (kept.map(\.screen) + screens.filter(\.hasMarks)).reduce(into: footings) { next, screen in
            next[screen.layer] = (footings[screen.layer] ?? MarkFooting()).standing(on: screen.middles, in: windows)
        }
    }

    /// Compares the windows with those that the marks were drawn on. Returns the screens of the last answer without the marks that have lost
    /// theirs, and hides what cannot be seen.
    func look(at windows: [DeskWindow], under screens: [DrawnScreen]) -> [DrawnScreen] {
        (latest, hasLooked) = (windows, true)
        if pictured?.isEmpty ?? true { pictured = windows }  // the pictures came without them, and nobody has looked before
        let up = Set((kept.map(\.screen) + screens).map(\.layer))
        footings = footings.filter { up.contains($0.key) }
        stand(screens, on: pictured ?? windows)
        let states = footings.mapValues { $0.states(in: windows) }, turned = turned
        func places(_ screen: DrawnScreen, _ state: MarkFooting.State) -> Set<Int> {
            Set((states[screen.layer] ?? []).enumerated().filter { $0.element == state }.map(\.offset))
        }
        let next = kept.compactMap { marks in
            marks.erasing(places(marks.screen, .lost)).flatMap { looked(at: $0, isInSight: !places($0.screen, .inSight).isDisjoint(with: $0.screen.left), windows) }
        }
        if next != kept { update(next) }
        let covered = screens.filter { screen in
            let staying = screen.left.subtracting(places(screen, .lost))
            return !staying.isEmpty && staying.isDisjoint(with: places(screen, .inSight))
        }
        if hidden != Set(covered.map(\.layer)) { hidden = Set(covered.map(\.layer)) }
        return screens.map { screen in
            let lost = turned.reduce(places(screen, .lost)) { $0.union(marks(on: screen, in: $1)) }.intersection(screen.left)
            guard !lost.isEmpty else { return screen }
            let ground = lost.compactMap { footings[screen.layer]?.window(of: $0)?.frame }
            last = last?.losing(ground)
            if pointed?.stands(on: ground) == true { pointed = nil }
            return screen.erasing(lost).losing(ground)
        }
    }

    /// Kept marks after a look. Nil once their window has been away for too long.
    private func looked(at marks: KeptMarks, isInSight: Bool, _ windows: [DeskWindow]) -> KeptMarks? {
        let titles = footings[marks.screen.layer]?.titles(in: windows) ?? [:]
        // Whether a step is over is not for a title to say: that changes while they type.
        let isOnItsPage = marks.isGuides || marks.screen.isFixed || !marks.titles.contains { number, title in titles[number].map { !MarkFooting.showsSame(title, $0) } ?? false }
        let since = isInSight && isOnItsPage ? nil : marks.hiddenSince ?? now()
        if let since, since.duration(to: now()) > Self.patience { return nil }
        return KeptMarks(screen: marks.screen, batch: marks.batch, titles: marks.titles.merging(titles) { first, _ in first }, hiddenSince: since, isGuides: marks.isGuides)
    }
}
