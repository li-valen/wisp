import CoreGraphics

/// What a short sentence asks for that Wisp does at once, without Claude: see `InstantWords`.
public enum InstantWish: Equatable, Sendable {
    case scroll(ScrollDirection, ScrollAmount = .usual)
    /// Keys that mean the same everywhere, or that were named.
    case key(KeyChord, times: Int = 1)
    /// Keys that do this in a browser and something else in other apps: cmd+R is Run in Xcode, and Reply in Mail.
    case browserKey(KeyChord)
    /// Where the pointer is. `mayMeanShown`: "click it" can also mean what Wisp has just pointed at.
    case click(ClickKind, mayMeanShown: Bool = false)
    /// About the last one of these.
    case again(InstantRepeat)
    case stop
}

public enum InstantRepeat: Equatable, Sendable {
    case same
    /// Only goes with something that there can be more of.
    case more, aLittle
    /// The way it went last, or down.
    case page
}

public enum ScrollAmount: Equatable, Sendable {
    /// Of 100 points each.
    case steps(Int)
    /// So many times what can be seen.
    case pages(Double)
    case allTheWay

    public static let usual = steps(LineLimits.usualScroll)
    static let aBit = steps(2), aLot = steps(12)

    /// Of a page, so that the last lines of what was read stay in sight.
    private static let partOfPage = 0.85
    private static let pointsPerStep = InputPlanner.pointsPerScrollStep
    /// For an app that does not say how high its window is.
    private static let usualHeight = 800.0
    /// 250,000 points, a book of some 300 pages.
    private static let wholeWay = 2_500

    /// - Parameter height: How much can be seen at once, in points.
    public func steps(inHeight height: Double?) -> Int {
        switch self {
        case let .steps(steps): steps
        case let .pages(pages): max(1, Int((pages * Self.partOfPage * (height ?? Self.usualHeight) / Self.pointsPerStep).rounded()))
        case .allTheWay: Self.wholeWay
        }
    }

    public var half: ScrollAmount {
        switch self {
        case let .steps(steps): .steps(max(1, (steps + 1) / 2))
        case let .pages(pages): .pages(pages / 2)
        case .allTheWay: .allTheWay
        }
    }
}

extension InstantWish {
    /// What "again" and its like mean after this one. Nil if they mean nothing then.
    public func repeated(_ how: InstantRepeat) -> InstantWish? {
        switch (how, self) {
        case (.same, .again), (.same, .stop): nil
        case (.same, _): self
        case let (.page, .scroll(direction, _)): .scroll(direction, .pages(1))
        case let (.aLittle, .scroll(direction, amount)): .scroll(direction, amount.half)
        case (.more, .scroll): self
        case let (.more, .key(chord, _)) where Self.zooms.contains(chord), let (.aLittle, .key(chord, _)) where Self.zooms.contains(chord): .key(chord)
        case (.page, _), (.more, _), (.aLittle, _): nil
        }
    }

    static let zoomIn = KeyChord(.character("="), .command), zoomOut = KeyChord(.character("-"), .command)
    private static let zooms = [zoomIn, zoomOut]
}
