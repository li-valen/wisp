import CoreGraphics
import Foundation
import LiveWatchCore
import WispHandsCore
import WispHandsFakes

// Stand-ins for the parts the others are building, and for the two protocols of HANDS.md that LiveWatch wraps.

/// Notes what the parts were asked to do, in order.
public final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []

    public init() {}

    public var all: [String] { lock.withLock { entries } }

    public func add(_ entry: String) {
        lock.withLock { entries.append(entry) }
    }

    /// What came before does not matter.
    public func forget() {
        lock.withLock { entries = [] }
    }
}

/// One box around every pixel that differs by more than a little. Slow, and only for small pictures.
public struct SimpleComparing: PictureComparing {
    private static let noise = 8

    public init() {}

    public func areas(from old: GrayImage, to new: GrayImage) -> [PixelRect] {
        guard old.bounds == new.bounds else { return [new.bounds] }
        let changed = (0..<new.height).flatMap { y in
            (0..<new.width).filter { x in abs(Int(old[x, y]) - Int(new[x, y])) > Self.noise }
                .map { PixelRect(x: $0, y: y, width: 1, height: 1) }
        }
        guard let first = changed.first else { return [] }
        return [changed.dropFirst().reduce(first) { $0.union($1) }]
    }
}

/// Knows of the changes the test names. It never waits: `quiet` is false if one of them ended less than `duration` before
/// `end`.
public struct FakeChanges: ChangeWatching {
    public let changes: [ScreenChange]

    public init(_ changes: [ScreenChange] = []) {
        self.changes = changes
    }

    public func change(on display: CGDirectDisplayID, since moment: ContinuousClock.Instant) async -> ScreenChange? {
        let new = changes.filter { $0.display == display && $0.lastAt > moment }
        guard let first = new.first, let last = new.last else { return nil }
        return ScreenChange(
            display: display, areas: new.flatMap(\.areas), firstAt: first.firstAt, lastAt: last.lastAt
        )
    }

    public func quiet(
        for duration: Duration, since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> Bool {
        try Task.checkCancellation()
        return !changes.contains { $0.lastAt > moment && $0.lastAt + duration > end }
    }

    public func appearance(
        since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> ScreenChange? {
        try Task.checkCancellation()
        return changes.first { $0.firstAt > moment && $0.firstAt <= end }
    }

    public func lastChange(since moment: ContinuousClock.Instant) async -> ContinuousClock.Instant? {
        changes.map(\.lastAt).filter { $0 > moment }.max()
    }
}

public struct FakeSentPictures: SentPictures {
    public let pictures: [SentPicture]

    public init(_ pictures: [SentPicture]) {
        self.pictures = pictures
    }

    public func picture(number: Int) async -> SentPicture? {
        pictures.last { $0.screen.number == number }
    }
}

/// HANDS.md's settling by accessibility events. Takes as long as the test says, on the test's clock.
public struct FakeEventSettling: ScreenSettling {
    public let log: CallLog
    public let clock: any WatchClock
    public let duration: Duration

    public init(log: CallLog, clock: any WatchClock, duration: Duration = .zero) {
        self.log = log
        self.clock = clock
        self.duration = duration
    }

    public func begin() async { log.add("begin settling") }

    public func settle(_ moment: SettleMoment) async throws {
        log.add("settle \(moment)")
        try await clock.sleep(until: clock.now + duration)
    }

    public func end() async { log.add("end settling") }
}

/// HANDS.md's element list. Aims at the middle of listed elements and at pixels exactly as told.
public struct FakeListing: ElementListing {
    public let log: CallLog
    public let list: ElementList
    public let context: ActionContext
    /// How the window of the task can be reached.
    public let place: Sight

    public init(
        log: CallLog, list: ElementList = ElementList(app: nil, elements: []), context: ActionContext = ActionContext(), sight: Sight = .inFront
    ) {
        place = sight
        self.log = log
        self.list = list
        self.context = context
    }

    public func begin() async { log.add("begin listing") }
    public func inFront() async -> FrontApp? { list.app }
    public func workplace() async -> FrontApp? { FrontApp(name: "Workplace", bundleID: "") }
    public func work(in app: FrontApp?) async { log.add("work in \(app?.name ?? "nothing")") }
    public func sight() async -> Sight { place }
    public func isUsed() async -> Bool { place != .inFront }
    public func canBeSeen() async -> Bool { place == .inFront }
    public func hasVisited(since moment: ContinuousClock.Instant) async -> Bool { true }
    public func namedWindow() async -> Int? { 4711 }
    public func judges(_ asksBeforeRisky: Bool) async { log.add("asks \(asksBeforeRisky)") }
    public func taskBegins() async { log.add("task begins") }

    public func read() async throws -> ElementList {
        log.add("read")
        return list
    }

    public func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        log.add("aim \(command)")
        guard case let .click(target, _) = command else { return Aim(context: context) }
        switch target {
        case .named: throw HandsFailure.notThere
        case let .pixel(pixel):
            guard let point = screens.lazy.compactMap({ $0.point(of: pixel) }).first else { throw HandsFailure.offScreen }
            return Aim(point: point, context: context)
        case let .element(id):
            guard let element = list.elements.first(where: { $0.id == id }) else { throw HandsFailure.gone }
            let middle = CGPoint(x: element.frame.midX, y: element.frame.midY)
            return Aim(point: middle, label: element.name, context: context)
        }
    }
}
