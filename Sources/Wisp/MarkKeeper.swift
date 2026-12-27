import Foundation
import WispCanvas
import WispCore

/// The marks of one screen that the person wants to keep.
struct KeptMarks: Equatable {
    let screen: DrawnScreen
    /// Since when their window is covered, minimized or on another desktop. They are shown again when it is back.
    var hiddenSince: ContinuousClock.Instant?
    var isInSight: Bool { hiddenSince == nil }
}

/// What becomes of marks once they are drawn: which ones stay because the person said so, which window they stand on, and what Claude marked
/// last. `Drawings` owns it.
///
/// Kept marks are like a pinned board. Neither the next question nor Claude takes them away, and they go with Escape, "clear that", or when
/// what is under them moves.
@MainActor
final class MarkKeeper: ObservableObject {
    /// What an answer marked. Without its texture, which takes some MB.
    private struct Shown {
        let screens: [DrawnScreen]
        var isWiped = false
        /// Nil while they are on the screen.
        var goneAt: ContinuousClock.Instant?
    }

    /// Later, "the wrong one" probably means something else.
    static let memory: Duration = .seconds(60)
    /// Some apps only hide a window that was closed, so nobody would ever hear of it.
    static let patience: Duration = .seconds(600)

    @Published private(set) var kept: [KeptMarks] = []
    /// What marks can sit on right now. Nothing for an answer that got no list of controls.
    var fit: () -> MarkFit = { .nothing }
    var now: () -> ContinuousClock.Instant = { .now }

    private var last: Shown?
    private var footings: [UUID: MarkFooting] = [:]
    /// The windows as they were at the last look, the frontmost first.
    private var desk: [DeskWindow] = []

    /// Whether Escape and "clear that" have something to take away here.
    var isShowing: Bool { kept.contains(where: \.isInSight) }

    // MARK: - Drawn

    /// What a new mark on this display has to keep clear of.
    func room(on display: CGRect) -> [CGRect] { kept.filter { $0.screen.displayFrame == display }.flatMap(\.screen.room) }

    func drew(on screens: [DrawnScreen]) { last = Shown(screens: screens.filter { !$0.marks.isEmpty }.map { $0.with(texture: nil) }) }

    /// The marks of the last answer have left the screen, or are kept from now on.
    func gone() { last?.goneAt = now() }

    /// What was marked is out of date, or nobody is to know it any more.
    func forget() { last = nil }

    // MARK: - Kept

    func keep(_ screens: [DrawnScreen]) { kept += screens.filter { !$0.marks.isEmpty }.map { KeptMarks(screen: $0) } }

    /// The person wants none of the marks any more.
    /// - Parameter isWithLast: Whether those of the last answer were still up, or are among the kept ones.
    func wipe(isWithLast: Bool) {
        if isWithLast || last?.screens.contains(where: isKept) == true {
            gone()
            last?.isWiped = true
        }
        if !kept.isEmpty { kept = [] }
    }

    private func isKept(_ screen: DrawnScreen) -> Bool { kept.contains { $0.screen.layer == screen.layer } }

    /// Something was scrolled in the window at this place, so what is marked there is somewhere else.
    func scrolled(at place: CGPoint) {
        drop { marks in
            guard let footing = footings[marks.screen.layer], !footing.windows.isEmpty else { return NSMouseInRect(place, marks.screen.displayFrame, false) }
            return footing.isUnder(place, in: desk)
        }
    }

    func displaysChanged(to frames: [CGRect]) { drop { !frames.contains($0.screen.displayFrame) } }

    private func drop(_ isGone: (KeptMarks) -> Bool) {
        let lost = kept.filter(isGone)
        guard !lost.isEmpty else { return }
        kept = kept.filter { !lost.contains($0) }
        if last?.screens.contains(where: { screen in lost.contains { $0.screen.layer == screen.layer } }) == true { forget() }
    }

    // MARK: - The windows under them

    /// The windows whose marks are up. Those are also looked for when they are not on the screen.
    var windows: Set<UInt32> { Set(footings.values.flatMap(\.windows).map(\.number)) }

    /// Compares the windows with those that the marks were drawn on. Returns the layers of the last answer that have to go, and where their
    /// windows were.
    func look(at windows: [DeskWindow], under screens: [DrawnScreen]) -> [UUID: [CGRect]] {
        desk = windows
        let shown = screens.filter { !$0.marks.isEmpty }
        footings = (kept.map(\.screen) + shown).reduce(into: [:]) { next, screen in
            next[screen.layer] = (footings[screen.layer] ?? MarkFooting()).standing(on: screen.middles, in: windows)
        }
        let states = footings.mapValues { $0.state(in: windows) }
        drop { states[$0.screen.layer] == .lost || $0.hiddenSince.map { $0.duration(to: now()) > Self.patience } ?? false }
        let next = kept.map { KeptMarks(screen: $0.screen, hiddenSince: states[$0.screen.layer] == .inSight ? nil : $0.hiddenSince ?? now()) }
        if next != kept { kept = next }
        let lost = Set(shown.map(\.layer)).intersection(states.filter { $0.value != .inSight }.keys)
        return footings.filter { lost.contains($0.key) }.mapValues { $0.windows.map(\.frame) }
    }

    // MARK: - For Claude

    /// What Claude has to know about its marks, with their places in these pictures. Changes nothing, and is the same before and after the
    /// marks went for this question.
    func note(on pictures: [CapturedScreen]) -> String? {
        let staying = kept.filter(\.isInSight).map(\.screen)
        var notes = [MarkNote.kept(Self.lines(of: staying, on: pictures))]
        if let last, last.goneAt.map({ $0.duration(to: now()) < Self.memory }) ?? true {
            let others = last.screens.filter { !isKept($0) }
            notes += [MarkNote.last(Self.lines(of: others, on: pictures), isWiped: last.isWiped)]
        }
        let told = notes.compactMap { $0 }
        return told.isEmpty ? nil : told.joined(separator: "\n\n")
    }

    private static func lines(of screens: [DrawnScreen], on pictures: [CapturedScreen]) -> [String] {
        screens.flatMap { screen -> [String] in
            guard let index = pictures.firstIndex(where: { $0.displayFrame == screen.displayFrame }) else { return [] }
            let size = pictures[index].image.size
            let (across, down) = (CGFloat(size.width) / CGFloat(screen.picture.width), CGFloat(size.height) / CGFloat(screen.picture.height))
            return screen.marks.compactMap { $0.line(across: across, down: down, screen: index + 1) }
        }
    }
}
