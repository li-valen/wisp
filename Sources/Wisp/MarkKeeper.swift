import Foundation
import WispCanvas
import WispCore

/// The marks of one screen that the person wants to keep.
struct KeptMarks: Equatable {
    let screen: DrawnScreen
    /// What was kept with the same words goes together, too.
    let batch: UUID
    /// What the windows under them were called when they were kept, by number.
    var titles: [UInt32: String] = [:]
    /// Since when their window is covered, minimized, on another desktop or shows another page. They are shown again when it is back.
    var hiddenSince: ContinuousClock.Instant?
    var isInSight: Bool { hiddenSince == nil }

    /// Nil when nothing is left.
    func erasing(_ places: Set<Int>) -> KeptMarks? {
        let screen = screen.erasing(places)
        return screen.hasMarks ? KeptMarks(screen: screen, batch: batch, titles: titles, hiddenSince: hiddenSince) : nil
    }
}

/// What becomes of marks once they are drawn: which ones stay because the person said so, which window they stand on, and what Claude marked
/// last. `Drawings` owns it.
///
/// Kept marks are like a pinned board. Neither the next question nor Claude takes them away, and they go with Escape, "clear that", or when
/// what is under them moves.
@MainActor
final class MarkKeeper: ObservableObject {
    /// Later, "the wrong one" probably means something else.
    static let memory: Duration = .seconds(60)
    /// Some apps only hide a window that was closed, and nobody would ever hear of it.
    static let patience: Duration = .seconds(4 * 3600)
    /// Said again so soon, "keep that" means the same marks.
    private static let echo: Duration = .seconds(10)

    @Published private(set) var kept: [KeptMarks] = [] { didSet { theirs = nil } }
    /// The layers of the last answer whose windows cannot be seen now.
    @Published private(set) var hidden: Set<UUID> = []
    /// What marks can sit on right now. Nothing for an answer that got no list of controls.
    var fit: () -> MarkFit = { .nothing }
    /// Where all windows are, for pictures that came without. Called off the main thread.
    var desk: (@Sendable () -> [DeskWindow]?)?
    var now: () -> ContinuousClock.Instant = { .now }

    /// The windows in the pictures of the answer, the frontmost first. Its marks belong to these, whatever is in front when they come.
    private(set) var pictured: [DeskWindow]?
    /// The mark for the last place that the companion pointed at. It is drawn only if the person wants to keep that.
    private(set) var pointed: DrawnScreen?
    private var last: MarkRecord?
    /// The same of the person's own last answer, while somebody else is answered.
    private var theirs: MarkRecord?
    /// Nothing was marked yet since the question.
    private var isNew = true
    private var keptAt: ContinuousClock.Instant?
    private var footings: [UUID: MarkFooting] = [:]
    /// The windows as they were at the last look, the frontmost first.
    private var latest: [DeskWindow] = []
    /// Whether that was after the pictures.
    private var hasLooked = false
    private var reading: Task<Void, Never>?
    /// The windows in which a step has pressed a button, with what each was called right before that. Called something else, it shows another page.
    private var followed: [UInt32: String] = [:]

    /// Whether Escape and "clear that" have something to take away here.
    var isShowing: Bool { kept.contains(where: \.isInSight) }
    var hasJustKept: Bool { isShowing && keptAt.map { $0.duration(to: now()) < Self.echo } ?? false }
    /// What was kept last.
    var newest: [KeptMarks] { kept.filter { $0.batch == kept.last?.batch } }
    /// Whether scrolling takes none of that away.
    var staysWhenScrolled: Bool { newest.allSatisfy(\.screen.isFixed) }

    func canSee(_ screen: DrawnScreen) -> Bool { !screen.seen.isEmpty && !hidden.contains(screen.layer) }

    // MARK: - Drawn

    /// An answer about these pictures begins, or its next turn.
    func begins(with pictures: [CapturedScreen]) {
        stopPointing()
        (pictured, isNew, hasLooked, followed) = (nil, true, false, [:])
        if !hidden.isEmpty { hidden = [] }
        goesOn(with: pictures)
    }

    /// The same page once more. What was marked stays where it stands.
    func goesOn(with pictures: [CapturedScreen]) {
        reading?.cancel()
        if let windows = pictures.lazy.compactMap(\.desk).first { return pictured = windows }
        guard let desk else { return }
        reading = Task { [weak self] in
            let windows = await Task.detached(priority: .userInitiated) { desk() }.value
            guard !Task.isCancelled else { return }
            self?.pictured = windows
        }
    }

    /// What a new mark on this display has to keep clear of.
    func room(on display: CGRect) -> [CGRect] { kept.filter { $0.screen.displayFrame == display }.flatMap(\.screen.room) }

    /// - Parameter isTold: Whether Claude may hear of it. A check of a proof remembers its gaps itself, and the next question may have nothing to
    ///   do with them.
    func drew(on screens: [DrawnScreen], isTold: Bool) {
        if let pictured { stand(screens, on: pictured) }
        last = isTold ? record().marking(screens) : nil
    }

    func pointed(at command: DrawCommand, on screen: DrawnScreen, isTold: Bool) {
        last = isTold ? record().pointing(at: command, on: screen) : nil
        pointed = screen.keeping(command, by: fit())
    }

    private func record() -> MarkRecord {
        defer { isNew = false }
        return last.flatMap { isNew || $0.goneAt != nil ? nil : $0 } ?? MarkRecord()
    }

    /// The last answer has nothing on the screen any more, or all of it is kept from now on.
    func gone() { if let last, last.goneAt == nil { self.last?.goneAt = now() } }

    /// Whatever it pointed at, nobody can mean that any more.
    func stopPointing() {
        if pointed != nil { pointed = nil }
        gone()
    }

    /// The companion flies on to a mark, so what it pointed at before is not shown any more.
    func leavesPoint() { if pointed != nil { pointed = nil } }

    /// What was marked is out of date, or nobody is to know it any more.
    func forget() { (last, pointed) = (nil, nil) }
    func screenChanged() {
        forget()
        theirs = nil
    }

    // MARK: - A guest

    /// Claude hears with the person's next question what it has marked for them, and nothing of what it marks for a guest. If something changes in the kept
    /// ones meanwhile, it hears of none.
    func guestComes() { (theirs, last) = (last, nil) }
    func guestGoes() { (last, theirs) = (theirs, nil) }

    // MARK: - Kept

    func keep(_ screens: [DrawnScreen]) {
        let batch = UUID(), marked = screens.filter(\.hasMarks)
        last = last?.keeping(marked)
        keptAt = now()
        kept += marked.map { KeptMarks(screen: $0, batch: batch, hiddenSince: hidden.contains($0.layer) ? now() : nil) }
        if let pictured { stand([], on: pictured) }
    }

    /// The person wants none of the marks any more.
    /// - Parameter isWithLast: Whether those of the last answer were still up, or are among the kept ones.
    func wipe(isWithLast: Bool) {
        if isWithLast || last?.screens.contains(where: isKept) == true { wiped() }
        if !kept.isEmpty { kept = [] }
    }

    /// Takes away what was kept last of all that can be seen.
    func wipeNewest() {
        guard let batch = kept.last(where: \.isInSight)?.batch else { return }
        let going = kept.filter { $0.batch == batch && $0.isInSight }
        if last?.screens.contains(where: { screen in going.contains { $0.screen.layer == screen.layer } }) == true { wiped() }
        kept = kept.filter { !going.contains($0) }
    }

    func wiped() {
        last?.goneAt = now()
        last?.isWiped = true
    }

    private func isKept(_ screen: DrawnScreen) -> Bool { kept.contains { $0.screen.layer == screen.layer } }

    /// Takes away single marks. The others stay as they are.
    func erase(_ places: (KeptMarks) -> Set<Int>) {
        let next = kept.compactMap { $0.erasing(places($0)) }
        guard next != kept else { return }
        update(next)
    }

    private func update(_ next: [KeptMarks]) {
        let before = kept
        kept = next
        guard let last, last.screens.contains(where: { screen in before.contains { $0.screen.layer == screen.layer } }) else { return }
        self.last = last.marking(last.screens.compactMap { screen in
            guard before.contains(where: { $0.screen.layer == screen.layer }) else { return screen }
            return next.first { $0.screen.layer == screen.layer }?.screen
        })
    }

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
    var windows: Set<UInt32> { Set(footings.values.flatMap(\.windows).map(\.number)) }

    /// Whether a look at the windows will say what becomes of all marks on these.
    func followsAll(_ screens: [DrawnScreen]) -> Bool {
        screens.hasMarks && !screens.contains { $0.hasMarks && footings[$0.layer]?.hasAllWindows != true }
    }

    private func stand(_ screens: [DrawnScreen], on windows: [DeskWindow]) {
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
        let isOnItsPage = marks.screen.isFixed || !marks.titles.contains { number, title in titles[number].map { !MarkFooting.showsSame(title, $0) } ?? false }
        let since = isInSight && isOnItsPage ? nil : marks.hiddenSince ?? now()
        if let since, since.duration(to: now()) > Self.patience { return nil }
        return KeptMarks(screen: marks.screen, batch: marks.batch, titles: marks.titles.merging(titles) { first, _ in first }, hiddenSince: since)
    }

    /// The marks of the last answer are fewer now. What is gone is not told any more.
    func changed(to screens: [DrawnScreen]) { if let last, !last.screens.isEmpty { self.last = last.marking(screens) } }

    // MARK: - For Claude

    /// What Claude has to know about its marks, with their places in these pictures. Changes nothing, and is the same before and after the
    /// marks went for this question.
    func note(on pictures: [CapturedScreen]) -> String? {
        let staying = kept.filter(\.isInSight).map(\.screen)
        var notes = [MarkNote.kept(MarkRecord.lines(of: staying, on: pictures))]
        if let last, last.goneAt.map({ $0.duration(to: now()) < Self.memory }) ?? true {
            let others = last.screens.filter { !isKept($0) } + last.points
            notes += [MarkNote.last(MarkRecord.lines(of: others, on: pictures), isWiped: last.isWiped)]
        }
        let told = notes.compactMap { $0 }
        return told.isEmpty ? nil : told.joined(separator: "\n\n")
    }
}
