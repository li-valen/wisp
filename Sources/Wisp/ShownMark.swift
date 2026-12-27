import AppKit
import WispCanvas

/// Something that an answer showed on a screen.
struct ShownMark: Equatable {
    enum Kind { case point, mark, text }

    let label: String
    /// On the desktop, with the room that `DrawnScreen.area(of:)` leaves around it.
    let area: CGRect
    /// The companion only flies to a point. An underlined text is there to be read, and nothing that could be done.
    let kind: Kind
    /// The control that is there, as the list of the front window has it. Nil when that does not know one.
    var control: CGRect?

    /// Without that room.
    var place: CGRect { area.insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom) }
}

/// What the person works in. Only numbers, and the name that everybody sees in the menu bar.
struct WorkPlace: Equatable {
    /// All of these are nil when they are not known, also while Wisp itself is in front.
    var app: String?
    var process: pid_t?
    var window: CGWindowID?

    @MainActor
    static func now() -> WorkPlace { WorkPlace(app: FrontApp.name(), process: FrontApp.process(), window: FrontWindow.number()) }

    /// Whether the window that was in front then is gone, or behind another one.
    func hasLeft(_ earlier: WorkPlace) -> Bool {
        if let window = earlier.window { return window != self.window }
        return earlier.process != nil && process != nil && earlier.process != process
    }
}

extension DrawCommand {
    /// The label and kind of a mark on a screen. Nil for a line on a board.
    var shown: (String, ShownMark.Kind)? {
        switch self {
        case let .point(_, label, _): return (label, .point)
        case let .circle(_, label, _), let .box(_, label, _), let .arrow(_, _, label, _), let .step(_, _, label, _): return (label, .mark)
        // A curve on a graph is to be looked at, too.
        case let .underline(_, _, label, _), let .pen(_, label, _), let .marker(_, label, _): return (label, .text)
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
    }
}
