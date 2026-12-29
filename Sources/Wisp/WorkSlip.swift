import Combine
import CoreGraphics

/// What stands on the paper under the menu bar: a line of words, and up to three buttons.
struct WorkSlip: Equatable {
    struct Button: Equatable {
        /// What it says, and what VoiceOver says for a sign.
        let name: String
        /// Drawn instead of the name.
        var sign: InkGlyph?
        let press: @MainActor () -> Void

        /// What it does cannot be compared.
        static func == (one: Button, other: Button) -> Bool { one.name == other.name && one.sign == other.sign }
    }

    static let mostButtons = 3

    let words: String
    let buttons: [Button]
    /// With a tick: it is over, and it went well.
    let isDone: Bool
    /// The last steps, which hang below while the pointer is on it.
    let steps: [WorkNews.Step]
    /// For a click anywhere on it, if it has no buttons.
    let onClick: (@MainActor () -> Void)?

    init(
        _ words: String, buttons: [Button] = [], isDone: Bool = false, steps: [WorkNews.Step] = [], onClick: (@MainActor () -> Void)? = nil
    ) {
        (self.words, self.buttons) = (words, Array(buttons.prefix(Self.mostButtons)))
        (self.isDone, self.steps, self.onClick) = (isDone, steps, onClick)
    }

    /// Whether it looks the same. What it does cannot be compared.
    static func == (one: WorkSlip, other: WorkSlip) -> Bool {
        (one.words, one.isDone) == (other.words, other.isDone) && one.buttons == other.buttons && one.steps == other.steps
    }
}

/// The slips that somebody has something to say on. Only one can be seen: the first in the order of `Owner` that has one. The others come back once it is gone.
@MainActor
final class WorkSlips: ObservableObject {
    /// Whose it is, the most important first.
    enum Owner: Int, CaseIterable {
        case task, guide
    }

    /// The one that can be seen.
    @Published private(set) var shown: WorkSlip?
    /// Whether the pointer is on it. Its window says so.
    var isPointedAt = false
    /// Where Wisp's panel is while it is open. It has a Stop of its own at the top, so the slip never lies over it.
    @Published var panel: CGRect?
    /// Where they have dragged it, from its usual place in the middle. For as long as Wisp runs, on every display.
    var moved: CGVector?
    /// What can be used in the window in front, on the desktop, if somebody has looked right before the slip comes.
    var controls: [CGRect]?
    /// Where a step will use the mouse. Set it before `Drawings.isLending`.
    var aims: [CGPoint] = []
    private var slips: [Owner: WorkSlip] = [:]

    subscript(_ owner: Owner) -> WorkSlip? { slips[owner] }

    /// Hands in what this one has to say now, in the place of what it said before. Nil takes it away.
    func show(_ slip: WorkSlip?, for owner: Owner) {
        slips = slips.filter { $0.key != owner }.merging(slip.map { [owner: $0] } ?? [:]) { _, new in new }
        // Also when it looks the same: its buttons may do something else by now.
        shown = Owner.allCases.lazy.compactMap { self.slips[$0] }.first
    }
}
