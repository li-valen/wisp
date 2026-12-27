import CoreGraphics

/// Where the panel goes on its screen, in AppKit global coordinates.
struct PanelPlace: Equatable {
    /// The screen without the menu bar and the Dock.
    let area: CGRect
    /// The icon in the menu bar. Nil when macOS has no room for it, and then the panel goes to the top right corner.
    let icon: CGRect?

    private static let gapBelowMenuBar: CGFloat = 6
    private static let margin: CGFloat = 8
    /// The companion and its label stay this close to what they point at, except sideways.
    private static let pointingRoom = Perch.offset + CompanionMetrics.bubbleHalfHeight
    /// How far the label reaches to its side.
    private static let labelRoom = Perch.offset + CompanionMetrics.bubbleReach

    private var top: CGFloat { min(icon?.minY ?? area.maxY, area.maxY) - Self.gapBelowMenuBar }
    private var sides: ClosedRange<CGFloat> { area.minX + Self.margin ... max(area.maxX - Self.margin, area.minX + Self.margin) }

    /// What a higher panel has to scroll in, so that its last row stays on the screen.
    var mostHeight: CGFloat { max(top - area.minY - Self.margin, 0) }

    /// Under the icon and inside the screen, or as far left as `left` says.
    func frame(for size: CGSize, left: CGFloat? = nil) -> CGRect {
        let last = max(sides.upperBound - size.width, sides.lowerBound)
        let wanted = left ?? icon.map { $0.midX - size.width / 2 } ?? last
        return CGRect(x: max(sides.lowerBound, min(wanted, last)), y: top - size.height, width: size.width, height: size.height)
    }

    /// Whether a panel is in the way of something that is pointed at.
    static func isCovering(_ place: CGPoint, by panel: CGRect) -> Bool {
        panel.insetBy(dx: -pointingRoom, dy: -pointingRoom).contains(place)
    }

    /// The left edge of the nearest spot beside something that is pointed at, clear of its label if there is room for that.
    /// Nil when the screen has no such spot.
    func leftEdge(for panel: CGRect, beside place: CGPoint) -> CGFloat? {
        let isLabelRight = place.x + Self.labelRoom <= area.maxX
        func nearest(_ left: CGFloat, _ right: CGFloat) -> CGFloat? {
            [place.x - left - panel.width, place.x + right].filter { $0 >= sides.lowerBound && $0 + panel.width <= sides.upperBound }
                .min { abs($0 - panel.minX) < abs($1 - panel.minX) }
        }
        return nearest(isLabelRight ? Self.pointingRoom : Self.labelRoom, isLabelRight ? Self.labelRoom : Self.pointingRoom)
            ?? nearest(Self.pointingRoom, Self.pointingRoom)
    }
}
