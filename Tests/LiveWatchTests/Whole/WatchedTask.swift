import CoreGraphics
import Foundation
@testable import LiveWatch
@testable import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import WispHandsFakes
import XCTest

/// Whole tasks: the real `LiveScreen` with all of its parts, and the hands' real reader and loop, on a `MadeUpMac`. Made up are
/// only the Mac, Claude, the camera and the time. As in Wisp, the camera takes the pictures of the question, and nothing is watched
/// before the first step.
@MainActor
class WatchedTaskCase: XCTestCase {
    nonisolated static let main = LiveDisplay(
        id: 1, pixelWidth: 800, pixelHeight: 500, frame: CGRect(x: 0, y: 0, width: 1200, height: 750)
    )
    /// To the left, so that its places are negative.
    nonisolated static let side = LiveDisplay(
        id: 2, pixelWidth: 640, pixelHeight: 400, frame: CGRect(x: -1280, y: 60, width: 1280, height: 800)
    )

    /// Where the mouse pointer is. LiveScreen draws it into the pictures.
    nonisolated static let pointer = CGPoint(x: 20, y: 20)

    let clock = VirtualClock()
    let stage = MadeUpStage()
    /// How much later it is each time the reader looks at its clock, as with an app that answers slowly.
    var readerDelay = Duration.zero
    private let work = WorkCount()
    private var changes: (any ChangeWatching)?
    /// Of the task that runs now, or ran last.
    private(set) var eyes: LiveEyes?
    /// Why the live view ended by itself, if it did.
    private(set) var troubles: [LiveFeedError] = []

    /// A Mac with one window, thing 1, on the main display.
    func mac(
        _ displays: [LiveDisplay] = [WatchedTaskCase.main], window: CGRect = CGRect(x: 60, y: 40, width: 1080, height: 660)
    ) -> MadeUpMac {
        let mac = MadeUpMac(displays: displays, clock: clock)
        mac.add(MadeUpMac.Thing(id: 1, role: "AXWindow", name: "Shop", frame: window, shade: 1))
        return mac
    }

    /// Carries out one task, and returns how it ended.
    /// - Parameters:
    ///   - watched: Claude begins with a key that does nothing, and goes on writing after this time. The live view is on by then. Nil: the
    ///     first step is one of the script's own, and nothing is watched yet when it is done.
    ///   - memory: What the connection remembers. Wisp sends whole pictures only, as if it were nothing.
    ///   - isSettledByEventsAlone: As it would be if the pictures had no say in when the screen is quiet.
    @discardableResult
    func run(
        _ claude: MadeUpClaude, on mac: MadeUpMac, watched: Duration? = .seconds(1), memory: PictureMemory = .forgotten,
        isSettledByEventsAlone: Bool = false
    ) async throws -> HandsOutcome {
        let feed = LiveScreen(screens: mac.capture, clock: clock)
        let live = parts(mac, feed)
        changes = await (live.tools.settling as? LiveSettler)?.changes
        claude.warmUp = watched
        let camera = MadeUpCamera(mac: mac, pointer: Self.pointer)
        let eyes = LiveEyes(parts: live, camera: camera) { camera.screens }
        self.eyes = eyes
        claude.isLive = { eyes.isLive }
        eyes.onTrouble = { [weak self] in self?.troubles.append($0) }
        stage.onFirstStep = { eyes.watch() }
        let tools = live.tools
        let loop = HandsLoop(
            brain: live.brain(claude), pictures: CountedPictures(pictures: eyes, work: work),
            listing: CountedListing(listing: tools.listing, work: work), hands: tools.hands,
            settling: isSettledByEventsAlone ? MadeUpEvents(mac: mac, clock: clock) : tools.settling, watcher: tools.watcher,
            stage: stage, poster: tools.poster, settings: HandsSettings(), mark: .plain
        )
        let answer = eyes.begin(memory: memory)
        let pictures = try await camera.pictures(of: nil)
        let task = Task { try await loop.run("Do it", pictures: pictures) }
        let result = await Task { try await self.finish(task, on: mac) }.result
        eyes.end(answer)
        try await stopped(mac, feed)
        return try result.get()
    }

    /// Nothing may be captured once the task is over, and no picture may be left.
    private func stopped(_ mac: MadeUpMac, _ feed: LiveScreen) async throws {
        let giveUp = ContinuousClock.now + .seconds(5)
        while !mac.capture.capturing.isEmpty, ContinuousClock.now < giveUp { try await Task.sleep(for: .milliseconds(1)) }
        XCTAssertEqual(mac.capture.capturing.count, 0, "it is still being captured")
        for display in mac.displays { XCTAssertNil(feed.newest(of: display.id)) }
    }

    private func parts(_ mac: MadeUpMac, _ feed: LiveScreen) -> LiveParts {
        let (clock, delay, looks) = (clock, readerDelay, LookCount())
        let tools = HandsTools(
            listing: ElementReader(desktop: mac, now: { clock.now + delay * looks.next() }), hands: MadeUpHands(),
            settling: MadeUpEvents(mac: mac, clock: clock), watcher: MadeUpWatcher(), poster: mac
        )
        return LiveParts(feed: feed, tools: tools, clock: clock) { Self.pointer }
    }

    // MARK: - Time

    /// Lets time pass until that work is done.
    private func finish<Value: Sendable>(_ work: Task<Value, Error>, on mac: MadeUpMac) async throws -> Value {
        var isDone = false
        let waiting = Task {
            defer { isDone = true }
            return try await work.value
        }
        try await pass(on: mac) { isDone }
        if !isDone { work.cancel() }
        return try await waiting.value
    }

    /// One capture interval after the other, each once everyone has done what the last one set off.
    func pass(on mac: MadeUpMac, until isOver: () -> Bool) async throws {
        let giveUp = clock.now + .seconds(60)
        while !isOver() {
            guard clock.now < giveUp else { return XCTFail("still going after a minute: \(mac.clicked)") }
            await clock.advance(by: WatchTiming.frameInterval)
            try mac.tick()
            // Comparing takes a while in a debug build. Once it answers, it has taken in the newest pictures.
            _ = await changes?.lastChange(since: clock.now)
            try await rest(unless: isOver)
        }
    }

    /// Returns once nobody computes any more, or a slow Mac would look like a slow Wisp.
    private func rest(unless isOver: () -> Bool) async throws {
        let giveUp = ContinuousClock.now + .seconds(2)
        var calm = 0
        while calm < 2, !isOver(), ContinuousClock.now < giveUp {
            try await Task.sleep(for: .milliseconds(1))
            calm = work.isGoingOn ? 0 : calm + 1
        }
    }

    // MARK: - Looking

    /// Claude's pictures, put together, have to be the screen. `except`: where a video runs.
    nonisolated static func assertClaudeSees(
        _ mac: MadeUpMac, _ claude: MadeUpClaude, except: CGRect? = nil, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        for display in mac.displays {
            let there = try MadeUpMacPicture.gray(of: mac.all, on: display, at: 0)
            let belief = try claude.belief(about: display)
            // A JPEG spreads a little over the edge.
            let hidden = [except?.insetBy(dx: -12, dy: -12), CGRect(origin: pointer, size: CGSize(width: 30, height: 40))]
                .compactMap { $0.flatMap(display.pixels) }
            var (wrong, count) = (0, 0)
            for y in stride(from: 0, to: there.height, by: 3) {
                for x in stride(from: 0, to: there.width, by: 3) where !hidden.contains(where: { $0.contains(x: x, y: y) }) {
                    count += 1
                    // A JPEG is a little off around letters.
                    if abs(Int(there.bytes[y * there.width + x]) - Int(belief.bytes[y * there.width + x])) > 60 { wrong += 1 }
                }
            }
            XCTAssertLessThan(Double(wrong) / Double(count), 0.0005, "display \(display.id): \(wrong)", file: file, line: line)
        }
    }
}

/// How many looks are under way. Whatever else a task does takes no time to speak of, or waits on the made-up clock.
final class WorkCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var isGoingOn: Bool { lock.withLock { count > 0 } }

    func during<Value>(_ body: () async throws -> Value) async rethrows -> Value {
        lock.withLock { count += 1 }
        defer { lock.withLock { count -= 1 } }
        return try await body()
    }
}

private struct CountedPictures: PictureTaking {
    let pictures: any PictureTaking
    let work: WorkCount

    func pictures(of screen: Int?) async throws -> [HandsPicture] {
        try await work.during { try await pictures.pictures(of: screen) }
    }

    func pictures(of screen: Int, only window: Int) async throws -> [HandsPicture] {
        try await work.during { try await pictures.pictures(of: screen, only: window) }
    }

    func isStillAllowed() async throws { try await pictures.isStillAllowed() }
}

private struct CountedListing: ElementListing {
    let listing: any ElementListing
    let work: WorkCount

    func begin() async { await listing.begin() }
    func inFront() async -> FrontApp? { await work.during { await listing.inFront() } }
    func workplace() async -> FrontApp? { await work.during { await listing.workplace() } }
    func work(in app: FrontApp?) async { await work.during { await listing.work(in: app) } }
    func sight() async -> Sight { await work.during { await listing.sight() } }
    func lastSight() async -> Sight { await work.during { await listing.lastSight() } }
    func isUsed() async -> Bool { await work.during { await listing.isUsed() } }
    func canBeSeen() async -> Bool { await work.during { await listing.canBeSeen() } }
    func hasVisited(since moment: ContinuousClock.Instant) async -> Bool { await work.during { await listing.hasVisited(since: moment) } }
    func hasTyped(since moment: ContinuousClock.Instant) async -> Bool { await work.during { await listing.hasTyped(since: moment) } }
    func namedWindow() async -> Int? { await work.during { await listing.namedWindow() } }
    func taskBegins() async { await work.during { await listing.taskBegins() } }
    func preview(isNew: Bool) async throws -> ElementList { try await work.during { try await listing.preview(isNew: isNew) } }
    func adopt(_ list: ElementList) async { await listing.adopt(list) }
    func judges(_ asksBeforeRisky: Bool) async { await listing.judges(asksBeforeRisky) }
    func read() async throws -> ElementList { try await work.during { try await listing.read() } }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        try await work.during { try await listing.aim(command, on: screens) }
    }
}

/// Takes single pictures of a `MadeUpMac`, as Wisp's own camera does: with the mouse pointer in them, and as JPEGs.
@MainActor
final class MadeUpCamera: PictureTaking {
    struct NoDisplay: Error {}

    private let mac: MadeUpMac
    private let pointer: CGPoint
    /// The displays when the question was asked, number 1 first. The numbers stay.
    private var displays: [LiveDisplay] = []
    /// How many it has taken.
    private(set) var count = 0

    init(mac: MadeUpMac, pointer: CGPoint) { (self.mac, self.pointer) = (mac, pointer) }

    var screens: [ScreenFrame] { displays.enumerated().map { $1.numbered($0 + 1) } }

    func pictures(of screen: Int?) async throws -> [HandsPicture] {
        if displays.isEmpty { displays = mac.displays }
        return try screens.filter { screen == nil || $0.number == screen }.map { screen in
            let display = displays[screen.number - 1]
            guard mac.displays.contains(display) else { throw NoDisplay() }
            count += 1
            let tip = display.pixels(of: CGRect(origin: pointer, size: CGSize(width: 1, height: 1)))
            let buffer = try MadeUpMacPicture.buffer(of: mac.all, on: display, at: count)
            let jpeg = try BufferPicture.converting(buffer).jpeg(of: display.bounds, pointer: tip.map { CGPoint(x: $0.x, y: $0.y) })
            return HandsPicture(jpeg: jpeg, label: "Screen \(screen.number)", screen: screen)
        }
    }
}

@MainActor
final class MadeUpStage: HandsStage {
    private(set) var heard = ""
    /// Called right before the first step.
    var onFirstStep: () -> Void = {}
    /// Called when the companion takes off, on its way to the target.
    var onFlight: (Aim) async -> Void = { _ in }

    func willAct() { onFirstStep() }
    func hear(_ text: String) { heard += text }
    func replyEnded() {}
    func approach(_ aim: Aim, for command: HandCommand) async { await onFlight(aim) }
    func confirm(_ question: RiskQuestion) async -> Bool {
        XCTFail("nobody expected a question")
        return false
    }
}

@MainActor
final class MadeUpWatcher: StopWatching {
    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) {}
    func stop() {}
}

/// Clicks where it was told, through the gate.
struct MadeUpHands: HandsActing {
    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try gate.check()
        guard case .click = command, let point = aim.point else { return .done }
        for event in [InputEvent.move(to: point), .buttonDown(.left, at: point), .buttonUp(.left, at: point)] {
            try gate.post(event)
        }
        return .done
    }
}

/// The hands' own rule for when it is quiet, over what the Mac reports through accessibility.
actor MadeUpEvents: ScreenSettling {
    private let mac: MadeUpMac
    private let clock: VirtualClock
    private var step: ContinuousClock.Instant

    init(mac: MadeUpMac, clock: VirtualClock) {
        (self.mac, self.clock, step) = (mac, clock, clock.now)
    }

    func begin() { step = clock.now }
    func end() {}

    func settle(_ moment: SettleMoment) async throws {
        if case .after = moment { step = clock.now }
        let (rule, step) = (QuietRule(moment), step)
        while case let .wait(time) = rule.answer(step: step, lastEvent: mac.lastEvent, now: clock.now) {
            try await clock.sleep(until: clock.now + time)
        }
    }
}

private final class LookCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func next() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }
}
