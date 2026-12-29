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
    /// It belongs to a guide that shows a step. Nobody has kept it, so neither Escape nor "clear that" is about it, and Claude hears of the step and not of
    /// the mark. See Drawings+Guide.swift.
    var isGuides = false
    var isInSight: Bool { hiddenSince == nil }

    /// Nil when nothing is left.
    func erasing(_ places: Set<Int>) -> KeptMarks? {
        let screen = screen.erasing(places)
        return screen.hasMarks ? KeptMarks(screen: screen, batch: batch, titles: titles, hiddenSince: hiddenSince, isGuides: isGuides) : nil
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

    // What can be set from here on is set only in this file and in MarkKeeper+Windows.swift.
    @Published var kept: [KeptMarks] = [] { didSet { theirs = nil } }
    /// The layers of the last answer whose windows cannot be seen now.
    @Published var hidden: Set<UUID> = []
    /// What marks can sit on right now. Nothing for an answer that got no list of controls.
    var fit: () -> MarkFit = { .nothing }
    /// Where all windows are, for pictures that came without. Called off the main thread.
    var desk: (@Sendable () -> [DeskWindow]?)?
    var now: () -> ContinuousClock.Instant = { .now }

    /// The windows in the pictures of the answer, the frontmost first. Its marks belong to these, whatever is in front when they come.
    var pictured: [DeskWindow]?
    /// The mark for the last place that the companion pointed at. It is drawn only if the person wants to keep that.
    var pointed: DrawnScreen?
    var last: MarkRecord?
    /// The same of the person's own last answer, while somebody else is answered.
    private var theirs: MarkRecord?
    /// Nothing was marked yet since the question.
    private var isNew = true
    private var keptAt: ContinuousClock.Instant?
    var footings: [UUID: MarkFooting] = [:]
    /// The windows as they were at the last look, the frontmost first.
    var latest: [DeskWindow] = []
    /// Whether that was after the pictures.
    var hasLooked = false
    private var reading: Task<Void, Never>?
    /// The windows in which a step has pressed a button, with what each was called right before that. Called something else, it shows another page.
    var followed: [UInt32: String] = [:]
    /// Where the ring of a guide is, or was until it was scrolled away. It is asked for as long as the step lasts.
    var guidesWindow: UInt32?

    /// Those that the person wanted to keep.
    private var own: [KeptMarks] { kept.filter { !$0.isGuides } }
    /// Whether Escape and "clear that" have something to take away here.
    var isShowing: Bool { own.contains(where: \.isInSight) }
    var hasJustKept: Bool { isShowing && keptAt.map { $0.duration(to: now()) < Self.echo } ?? false }
    /// What was kept last.
    var newest: [KeptMarks] { own.filter { $0.batch == own.last?.batch } }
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
        if !own.isEmpty { kept = kept.filter(\.isGuides) }
    }

    /// Takes away what was kept last of all that can be seen.
    func wipeNewest() {
        guard let batch = own.last(where: \.isInSight)?.batch else { return }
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

    func update(_ next: [KeptMarks]) {
        let before = kept
        kept = next
        guard let last, last.screens.contains(where: { screen in before.contains { $0.screen.layer == screen.layer } }) else { return }
        self.last = last.marking(last.screens.compactMap { screen in
            guard before.contains(where: { $0.screen.layer == screen.layer }) else { return screen }
            return next.first { $0.screen.layer == screen.layer }?.screen
        })
    }

    /// The marks of the last answer are fewer now. What is gone is not told any more.
    func changed(to screens: [DrawnScreen]) { if let last, !last.screens.isEmpty { self.last = last.marking(screens) } }

    // MARK: - For Claude

    /// What Claude has to know about its marks, with their places in these pictures. Changes nothing, and is the same before and after the
    /// marks went for this question.
    func note(on pictures: [CapturedScreen]) -> String? {
        let staying = own.filter(\.isInSight).map(\.screen)
        var notes = [MarkNote.kept(MarkRecord.lines(of: staying, on: pictures))]
        if let last, last.goneAt.map({ $0.duration(to: now()) < Self.memory }) ?? true {
            let others = last.screens.filter { !isKept($0) } + last.points
            notes += [MarkNote.last(MarkRecord.lines(of: others, on: pictures), isWiped: last.isWiped)]
        }
        let told = notes.compactMap { $0 }
        return told.isEmpty ? nil : told.joined(separator: "\n\n")
    }
}
