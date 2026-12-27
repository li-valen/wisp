import CoreGraphics

/// How far everything around a place is scrolled, as its scroll bars say.
///
/// Whether something has moved is read from them and not from what the app reports: Safari's pages take the wish to be told, and then report
/// nothing when they scroll.
public struct ScrollSight: Equatable, Sendable {
    public enum Stuck: Equatable, Sendable {
        /// There is nothing more that way.
        case atEnd
        case notMoving
    }

    /// From 0 to 1, from the inside out.
    let positions: [Double]
    /// How much can be seen at once, in points.
    public let height: Double?
    let isInPage: Bool
    /// Whether all of it was looked at, up to the window.
    let isWhole: Bool

    public init(positions: [Double], height: Double?, isInPage: Bool, isWhole: Bool) {
        (self.positions, self.height, self.isInPage, self.isWhole) = (positions, height, isInPage, isWhole)
    }

    /// Whether a second look can tell that nothing has moved.
    public var canTell: Bool { isWhole && !positions.isEmpty }
    /// Pages that say nothing about scrolling count as well.
    public var canScroll: Bool { !positions.isEmpty || isInPage }

    /// Nil when something has moved, and when nobody can tell.
    public func stuck(going direction: ScrollDirection, since before: ScrollSight) -> Stuck? {
        guard canTell, before.isWhole, positions == before.positions else { return nil }
        let end = [.down, .right].contains(direction) ? 1.0 : 0
        if positions.allSatisfy({ abs($0 - end) < 0.0005 }) { return .atEnd }
        return isInPage ? nil : .notMoving
    }
}

/// A listing that can tell how far something is scrolled.
public protocol ScrollReading: Sendable {
    /// Nil when the app does not answer. Gives up after `limit`, because the person waits.
    func scrollSight(at point: CGPoint, going direction: ScrollDirection, within limit: Duration) async -> ScrollSight?
}

/// A node that names its scroll bars.
public protocol ScrollingNode: AccessNode {
    /// From 0 to 1. Nil without a scroll bar of that kind.
    func scrollPosition(isVertical: Bool) throws -> Double?
}

extension ElementReader: ScrollReading {
    /// Smaller ones, such as the box for a message, are no measure for a page.
    private static var smallestPage: Double { 200 }

    public func scrollSight(at point: CGPoint, going direction: ScrollDirection, within limit: Duration) async -> ScrollSight? {
        let isVertical = [.up, .down].contains(direction), end = now() + limit
        var positions: [Double] = [], height: Double?, isInPage = false
        do {
            var next = try desktop.node(at: point)
            for _ in 0 ..< AimLimits.levels {
                guard now() < end else { return ScrollSight(positions: positions, height: height, isInPage: isInPage, isWhole: false) }
                guard let node = next else { break }
                let outline = try node.outline()
                if outline.role == "AXWindow" { break }
                isInPage = isInPage || outline.isPage
                if outline.role == "AXScrollArea" {
                    if let position = try (node as? any ScrollingNode)?.scrollPosition(isVertical: isVertical) { positions.append(position) }
                    if height == nil, let own = outline.frame?.height, own >= Self.smallestPage { height = own }
                }
                next = try node.parent()
            }
        } catch { return nil }
        return ScrollSight(positions: positions, height: height, isInPage: isInPage, isWhole: true)
    }
}
