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
    case open(OpenWish)
    /// Word for word, where the cursor is.
    case type(String)
    case volume(VolumeWish)
    case answer(AnswerUse)
    case shot(ShotWish)
}

public enum InstantRepeat: Equatable, Sendable {
    case same
    /// Only goes with something that there can be more of.
    case more, aLittle
    /// The way it went last, or down.
    case page
    /// This way, as far as the last time: "scroll back up".
    case towards(ScrollDirection)
    /// To the next page of a browser, right after going back. At any other time "forward" can be about a mail.
    case forward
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
        case (.same, .again), (.same, .stop), (.same, .open), (.same, .type), (.same, .answer): nil
        case let (.aLittle, .volume(change)): .volume(change.half)
        case (.more, .volume(.by)): self
        case (.same, _): self
        case let (.page, .scroll(direction, _)): .scroll(direction, .pages(1))
        case let (.aLittle, .scroll(direction, amount)): .scroll(direction, amount.half)
        case (.more, .scroll): self
        case let (.more, .key(chord, _)) where Self.zooms.contains(chord), let (.aLittle, .key(chord, _)) where Self.zooms.contains(chord): .key(chord)
        // Whoever went to the end does not mean the top with "back up".
        case let (.towards(direction), .scroll(last, amount)) where amount != .allTheWay && direction.isVertical == last.isVertical:
            .scroll(direction, amount)
        case (.forward, .browserKey(Self.goBack)), (.forward, .browserKey(Self.goForward)): .browserKey(Self.goForward)
        case (.page, _), (.more, _), (.aLittle, _), (.towards, _), (.forward, _): nil
        }
    }

    static let undo = KeyChord(.character("z"), .command)
    static let nextTab = KeyChord(.named(.tab), .control), previousTab = KeyChord(.named(.tab), [.control, .shift])

    /// Whether it may have changed something that Command+Z takes back. Scrolling, going to another tab and zooming do not.
    public var isUndoneByKey: Bool {
        switch self {
        case let .key(chord, _): !isZoom && ![Self.nextTab, Self.previousTab].contains(chord)
        case .click, .type, .answer(.insert), .answer(.paste): true
        case .scroll, .browserKey, .again, .stop, .open, .volume, .answer(.copy), .shot: false
        }
    }

    /// It is about whatever the pointer is on when it is carried out.
    public var isScroll: Bool { if case .scroll = self { true } else { false } }
    /// Nothing on the screen changes with it.
    public var isAboutSound: Bool { if case .volume = self { true } else { false } }

    /// Whether all of a page moves on it, although it stays the same page.
    public var isZoom: Bool { if case let .key(chord, _) = self { Self.zooms.contains(chord) } else { false } }

    static let goBack = KeyChord(.character("["), .command), goForward = KeyChord(.character("]"), .command)
    static let zoomIn = KeyChord(.character("="), .command), zoomOut = KeyChord(.character("-"), .command)
    private static let zooms = [zoomIn, zoomOut]
}

extension InstantRepeat {
    /// What it means when there was nothing that it could be about. Nil if it means nothing then.
    public var alone: InstantWish? {
        switch self {
        case .page: .scroll(.down, .pages(1))
        case let .towards(direction): .scroll(direction, .usual)
        case .same, .more, .aLittle, .forward: nil
        }
    }
}

extension ScrollDirection {
    var isVertical: Bool { self == .up || self == .down }
}
