import CoreGraphics

/// Where the slip hangs: under the menu bar of the display with the pointer, in the middle if that hides nothing. Many windows have their address field, their
/// tabs or their tools right there, so it goes along the edge to where it covers the least of them. Everything is in AppKit global coordinates.
struct WorkSlipPlace {
    /// The display with the menu bar first.
    let displays: [Display]
    let pointer: CGPoint
    /// Marks, boards, the panel and other windows of Wisp's.
    var shown: [CGRect] = []
    /// What can be clicked in the window in front.
    var controls: [CGRect] = []
    /// Where they have dragged it. Then nothing else counts.
    var moved: CGVector?
    var size = WorkSlipView.size

    /// To the menu bar, and to the sides.
    private static let gap: CGFloat = 4, margin: CGFloat = 8
    /// Of a menu bar that hides itself. It comes down when the pointer is at the edge, and lies under the slip then.
    private static let hiddenBar: CGFloat = 25
    private static let stride: CGFloat = 22
    /// Around the pointer: the next click is for what is there.
    private static let handRoom: CGFloat = 60
    /// A point further from the middle has to show so many square points more.
    private static let wayCost: CGFloat = 2
    /// How much worse it is to lie on something that Wisp shows.
    private static let shownCost: CGFloat = 10

    var frame: CGRect? {
        guard let display = displays.first(where: { $0.holds(pointer) }) ?? displays.first else { return nil }
        let usual = Self.usual(on: display, size: size)
        if let moved { return usual.offsetBy(dx: moved.dx, dy: moved.dy).moved(inside: Self.room(of: display)) }
        return Self.along(usual, in: Self.room(of: display)).min { cost(of: $0, from: usual) < cost(of: $1, from: usual) }
    }

    /// In the middle, right under the menu bar.
    static func usual(on display: Display, size: CGSize = WorkSlipView.size) -> CGRect {
        let room = room(of: display)
        return CGRect(x: (room.midX - size.width / 2).rounded(), y: room.maxY - size.height, width: size.width, height: size.height)
    }

    /// Below the menu bar and the notch, also while the menu bar hides itself or lies on another display.
    static func room(of display: Display) -> CGRect {
        let (room, bar) = (display.visibleFrame, max(display.notch, hiddenBar))
        let top = min(room.maxY, display.frame.maxY - bar) - gap
        return CGRect(x: room.minX + margin, y: room.minY, width: room.width - 2 * margin, height: top - room.minY)
    }

    /// The middle first, and then more and more to both sides.
    private static func along(_ usual: CGRect, in room: CGRect) -> [CGRect] {
        let most = Int(max(0, (room.width - usual.width) / 2 / stride))
        return [usual] + (0..<most).flatMap { step in
            [1, -1].map { usual.offsetBy(dx: CGFloat(step + 1) * stride * $0, dy: 0) }
        }
    }

    private func cost(of place: CGRect, from usual: CGRect) -> CGFloat {
        let hand = CGRect(center: CGRect(origin: pointer, size: .zero), size: CGSize(width: Self.handRoom, height: Self.handRoom))
        let covered = controls.reduce(0) { $0 + $1.intersection(place).area }, hidden = (shown + [hand]).reduce(0) { $0 + $1.intersection(place).area }
        return covered + Self.shownCost * hidden + Self.wayCost * abs(place.midX - usual.midX)
    }
}
