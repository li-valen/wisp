import CoreGraphics
import WispHandsCore

/// The displays with one pixel for each point, so that the place of the pointer is a pixel that a step can name.
@MainActor
struct PointerMap {
    let screens: [ScreenFrame]

    /// - Parameter displays: In AppKit global coordinates, as the pointer is.
    init(displays: [CGRect]) {
        screens = displays.enumerated().map { index, frame in
            ScreenFrame(
                number: index + 1, pixelWidth: Int(frame.width), pixelHeight: Int(frame.height),
                frame: QuartzSpace.flipped(frame, mainHeight: TaskCamera.mainHeight)
            )
        }
    }

    /// In Quartz global points, as the hands know it.
    func place(of pointer: CGPoint) -> CGPoint { QuartzSpace.flipped(pointer, mainHeight: TaskCamera.mainHeight) }
    /// Nil when it is on no display.
    func target(at place: CGPoint) -> HandTarget? { screens.lazy.compactMap { $0.pixel(of: place) }.first.map(HandTarget.pixel) }
}

/// Where a spoken scroll goes, and whether it has moved anything. Only the scroll bars can say that for certain, and not every app has some.
@MainActor
struct InstantScroll {
    /// How long one look for them may hold up the scroll.
    private static let sightTime: Duration = .milliseconds(15)
    /// When it has to be seen in them.
    private static let scrollTime: Duration = .milliseconds(300)
    /// How far the pointer can be from where Wisp has put it, in points, without anybody having moved it.
    private static let slack = 3.0

    private let direction: ScrollDirection
    private let pointer: CGPoint
    private let place: CGPoint?
    /// The pointer. Nil when it is the middle of the window in front.
    private let target: HandTarget?
    private let window: CGRect?
    private let before: ScrollSight?
    private let listing: any ElementListing

    /// What the pointer is on, if that scrolls, also in a window behind. If it is on a toolbar or beside the window in front, the middle of that window.
    /// Some apps say nothing about scrolling. Then the wheel turns at the pointer, if that is in the window in front.
    /// - Parameter isTyped: Then nobody has pointed at anything, and it is always the window in front.
    static func find(
        _ direction: ScrollDirection, from pointer: CGPoint, isTyped: Bool, in app: WispHandsCore.FrontApp?, on map: PointerMap,
        by listing: any ElementListing
    ) async -> InstantScroll {
        func look(at place: CGPoint?, isAtPointer: Bool) async -> InstantScroll {
            let sight = if let place { await sight(at: place, direction, listing) } else { ScrollSight?.none }
            return InstantScroll(
                direction: direction, pointer: pointer, place: place, target: isAtPointer ? place.flatMap(map.target) : nil, window: app?.frame,
                before: sight, listing: listing
            )
        }
        let middle = app?.middle(on: map.screens)
        guard !isTyped else { return await look(at: middle, isAtPointer: false) }
        let there = await look(at: pointer, isAtPointer: true), isInFront = app?.frame?.contains(pointer) ?? true
        if there.before?.canScroll == true || isInFront && there.before?.isStill != true { return there }
        let inside = await look(at: middle, isAtPointer: false)
        return isInFront && inside.before?.canScroll != true ? there : inside
    }

    func step(_ amount: ScrollAmount) -> HandStep {
        // Of what is scrolled, or of the window.
        let height = before?.height ?? window.map { Double($0.height) }
        return HandStep(.scroll(direction, steps: amount.steps(inHeight: height), at: target))
    }

    /// Where the pointer was before it had to go to the middle of the window. Nil if it did not, or if they have moved it since.
    func wayBack(from now: CGPoint) -> CGPoint? {
        guard target == nil, let place, hypot(now.x - place.x, now.y - place.y) <= Self.slack else { return nil }
        return pointer
    }

    /// Looks again once it must have moved. Nil if it has, and if nobody can tell.
    func news() async throws -> InstantHands.News? {
        guard let place, let before, before.canTell else { return nil }
        try await Task.sleep(for: Self.scrollTime)
        try Task.checkCancellation()
        switch await Self.sight(at: place, direction, listing)?.stuck(going: direction, since: before) {
        case .atEnd: return .shows(end)
        case .notMoving: return .shows("That didn't scroll.")
        case nil: return nil
        }
    }

    private static func sight(at place: CGPoint, _ direction: ScrollDirection, _ listing: any ElementListing) async -> ScrollSight? {
        await (listing as? any ScrollReading)?.scrollSight(at: place, going: direction, within: sightTime)
    }

    private var end: String {
        switch direction {
        case .up: "That's the top."
        case .down: "That's the end."
        case .left, .right: "That's as far as it goes."
        }
    }
}
