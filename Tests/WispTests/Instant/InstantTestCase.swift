import CoreGraphics
@testable import WispHandsCore
import WispHandsFakes
import XCTest
@testable import Wisp

/// A window that scrolls, on a Mac that is made up: it notes what is done to it and posts nothing.
final class MadeUpWindow: ElementListing, ScrollReading, CursorReading, HandsActing, EventPosting, @unchecked Sendable {
    typealias App = WispHandsCore.FrontApp

    private let lock = NSLock()
    private var commands: [HandCommand] = [], events: [InputEvent] = [], places: [CGPoint] = []
    private var firstAt: ContinuousClock.Instant?
    /// Set these before anything is asked.
    var app: App? = App(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries", frame: CGRect(x: 0, y: 0, width: 1512, height: 1000))
    var context = ActionContext()
    var failure: (any Error)?
    /// What the scroll bars say at each look. The last one stays. Without any, the app says nothing about scrolling.
    var sights: [ScrollSight] = []
    var cursor = CursorPlace.unknown
    /// Where something scrolls outside of the window in front.
    var other: CGRect?
    var commandTime: Duration = .zero
    var onPerform: @Sendable (HandCommand) -> Void = { _ in }

    var performed: [HandCommand] { lock.withLock { commands } }
    var posted: [InputEvent] { lock.withLock { events } }
    var looksAt: [CGPoint] { lock.withLock { places } }
    var firstCommandAt: ContinuousClock.Instant? { lock.withLock { firstAt } }

    func begin() {}
    func read() -> ElementList { ElementList(app: app, elements: []) }
    func inFront() async -> App? { app }
    func cursorPlace() async -> CursorPlace { cursor }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) throws -> Aim {
        if let failure { throw failure }
        var context = ActionContext(app: app, kind: context.kind, name: context.name)
        context.isUnnamed = self.context.isUnnamed
        switch command {
        case let .click(.pixel(pixel), _), let .scroll(_, _, .pixel(pixel)?):
            guard let point = screens.lazy.compactMap({ $0.point(of: pixel) }).first else { throw HandsFailure.offScreen }
            return Aim(point: point, context: context)
        default: return Aim(context: context)
        }
    }

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try gate.check()
        lock.withLock {
            commands += [command]
            firstAt = firstAt ?? .now
        }
        onPerform(command)
        try await Task.sleep(for: commandTime)
        try gate.check()
        return .done
    }

    func scrollSight(at point: CGPoint, going direction: ScrollDirection, within limit: Duration) async -> ScrollSight? {
        lock.withLock {
            places += [point]
            if let other, !other.contains(point) { return ScrollSight(positions: [], height: nil, isInPage: false, isWhole: true) }
            return sights.count > 1 ? sights.removeFirst() : sights.first
        }
    }

    func post(_ event: InputEvent) { lock.withLock { events += [event] } }
}

/// Short commands, from the words to what is done on a made-up Mac.
@MainActor
class InstantTestCase: HandsTestCase {
    let window = MadeUpWindow()
    let watcher = NotedWatcher()
    var person = Person.away

    func app(hearing words: String? = nil, clipboard: Clipboard? = nil) throws -> AppState {
        let (window, watcher, person) = (window, watcher, person)
        return try app(NotedHands(), tools: {
            HandsTools(listing: window, hands: window, settling: NoWait(), watcher: watcher, poster: window, person: person)
        }, hearing: words.map(Self.script) ?? SpokenScript(), clipboard: clipboard)
    }

    /// The stand-in ends every sentence with a question mark, and a command is none.
    private static func script(_ words: String) -> SpokenScript {
        var script = EarlyTestCase.script(words)
        script.finalText = words
        return script
    }

    /// The sentence with the pointer where it is, as if it had been said. Returns once something was done or told.
    @discardableResult
    func say(_ words: String, to app: AppState, about screen: Bool = false) async throws -> OwnAnswer? {
        let before = window.performed.count
        let own = app.ownAnswer(to: Sentence(text: words, isAboutScreen: screen, pointer: pointer, isSpoken: true))
        guard own == .done else { return own }
        try await eventually("“\(words)” was done") { (window.performed.count > before || app.notice != nil) && !app.drawings.isActing && app.phase == .idle }
        return own
    }

    /// The pointer as the hands know it.
    var place: CGPoint { QuartzSpace.flipped(pointer, mainHeight: TaskCamera.mainHeight) }

    /// - Parameter spot: Another one when something else lies under the pointer.
    static func bars(_ positions: Double..., height: Double? = nil, isInPage: Bool = false, spot: Int = 0) -> ScrollSight {
        ScrollSight(positions: positions, height: height, isInPage: isInPage, isWhole: true, spot: spot)
    }

    private struct NoWait: ScreenSettling {
        func begin() {}
        func settle(_ moment: SettleMoment) {}
        func end() {}
    }
}

extension HandCommand {
    /// Without the place, which is looked at on its own.
    var withoutPlace: HandCommand {
        switch self {
        case let .scroll(direction, steps, _): .scroll(direction, steps: steps)
        default: self
        }
    }

    var pixel: PicturePixel? {
        switch self {
        case let .scroll(_, _, .pixel(pixel)?), let .click(.pixel(pixel), _): pixel
        default: nil
        }
    }
}

extension TwoDisplays {
    /// The upper edge of the laptop's display, as the hands know it: its own height and that of the real main display differ in a test.
    @MainActor static var top: CGFloat { QuartzSpace.flipped(laptop.frame, mainHeight: TaskCamera.mainHeight).minY }
}
