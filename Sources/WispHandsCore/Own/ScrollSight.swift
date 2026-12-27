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
    /// How many areas around the place can scroll. Chrome has them, and no scroll bars.
    let areas: Int
    /// Stands for what lies at the place, and where: it is another number once that has moved. Nil if nobody looked.
    let spot: Int?

    /// - Parameter areas: As many as there are positions, if nothing is said.
    public init(positions: [Double], height: Double?, isInPage: Bool, isWhole: Bool, areas: Int? = nil, spot: Int? = nil) {
        (self.positions, self.height, self.isInPage, self.isWhole) = (positions, height, isInPage, isWhole)
        (self.areas, self.spot) = (areas ?? positions.count, spot)
    }

    /// Whether anything there can scroll.
    public var canScroll: Bool { areas > 0 || isInPage }
    /// Whether it is certain that nothing there can.
    public var isStill: Bool { isWhole && !canScroll }
    /// Whether a second look can tell that nothing has moved. An area without a readable scroll bar may move while the ones around it stand still.
    public var canTell: Bool { isWhole && areas > 0 && positions.count == areas && spot != nil }

    /// Nil when something has moved, and when nobody can tell. A part of a page can scroll by itself and names no area at all. Then what lies under the
    /// pointer has moved or is something else.
    public func stuck(going direction: ScrollDirection, since before: ScrollSight) -> Stuck? {
        guard canTell, before.canTell, positions == before.positions, spot == before.spot else { return nil }
        let end = [.down, .right].contains(direction) ? 1.0 : 0
        if positions.allSatisfy({ abs($0 - end) < 0.0005 }) { return .atEnd }
        return isInPage ? nil : .notMoving
    }
}

extension FrontApp {
    /// Where the wheel turns when a step names no place: in the middle of what can be seen of the window.
    public func middle(on screens: [ScreenFrame]) -> CGPoint? {
        frame.flatMap { ScreenPart.of($0, on: screens.map(\.frame)) }.map { CGPoint(x: $0.midX, y: $0.midY) }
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
        let end = now() + limit
        var positions: [Double] = [], height: Double?, isInPage = false, areas = 0, isWhole = true
        var place: (node: Node, outline: NodeOutline<Node>)?
        do {
            var next = try desktop.node(at: point)
            for _ in 0 ..< AimLimits.levels {
                guard let node = next else { break }
                guard now() < end else {
                    isWhole = false
                    break
                }
                let outline = try node.outline()
                place = place ?? (node, outline)
                if outline.role == "AXWindow" { break }
                isInPage = isInPage || outline.isPage
                if outline.role == "AXScrollArea" {
                    areas += 1
                    if let position = try (node as? any ScrollingNode)?.scrollPosition(isVertical: direction.isVertical) { positions.append(position) }
                    if height == nil, let own = outline.frame?.height, own >= Self.smallestPage { height = own }
                }
                next = try node.parent()
            }
            // It costs another call, and only says something together with all scroll bars.
            let spot = isWhole && areas > 0 && positions.count == areas && now() < end ? try place.map(spot) : nil
            return ScrollSight(positions: positions, height: height, isInPage: isInPage, isWhole: isWhole, areas: areas, spot: spot)
        } catch { return nil }
    }

    /// The pointer can also lie between the lines of a list, on the list itself. That stays where it is, and what is in it moves.
    private func spot(of node: Node, _ outline: NodeOutline<Node>) throws -> Int {
        let content = outline.children.isEmpty ? nil : outline.children[outline.children.count / 2]
        var hasher = Hasher()
        hasher.combine(node)
        hasher.combine(outline.children)
        for frame in [outline.frame, try content?.outline().frame] {
            for number in frame.map({ [$0.minX, $0.minY, $0.width, $0.height] }) ?? [] { hasher.combine(number) }
        }
        return hasher.finalize()
    }
}
