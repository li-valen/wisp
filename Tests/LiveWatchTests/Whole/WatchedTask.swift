import CoreGraphics
import Foundation
@testable import LiveWatch
@testable import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// Whole tasks: the real `LiveScreen` with all of its parts, and the hands' real reader and loop, on a `MadeUpMac`. Made up are
/// only the Mac, Claude and the time.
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
    private let work = WorkCount()
    private var changes: (any ChangeWatching)?

    /// A Mac with one window, thing 1, on the main display.
    func mac(
        _ displays: [LiveDisplay] = [WatchedTaskCase.main], window: CGRect = CGRect(x: 60, y: 40, width: 1080, height: 660)
    ) -> MadeUpMac {
        let mac = MadeUpMac(displays: displays, clock: clock)
        mac.add(MadeUpMac.Thing(id: 1, role: "AXWindow", name: "Shop", frame: window, shade: 1))
        return mac
    }

    /// Asks about a screen that has been watched for that long, and returns how it ended. `isSettledByEventsAlone`: as it would
    /// be if the pictures had no say in when the screen is quiet.
    @discardableResult
    func run(
        _ claude: MadeUpClaude, on mac: MadeUpMac, watched: Duration = .seconds(1), isSettledByEventsAlone: Bool = false
    ) async throws -> HandsOutcome {
        let feed = LiveScreen(screens: mac.capture, clock: clock)
        let live = parts(mac, feed)
        changes = await (live.tools.settling as? LiveSettler)?.changes
        let question = live.question()
        _ = try await finish(Task { [clock] in
            try await question.look(seenAfter: clock.now, pointer: Self.pointer)
        }, on: mac)
        let begin = clock.now
        try await pass(on: mac) { self.clock.now >= begin + watched }
        let look = try await finish(Task { [clock] in
            try await question.look(seenAfter: clock.now, pointer: Self.pointer)
        }, on: mac)
        await question.open(with: look, memory: .kept)
        let tools = live.tools
        let loop = HandsLoop(
            brain: live.brain(claude), pictures: CountedPictures(pictures: live.gate, work: work),
            listing: CountedListing(listing: tools.listing, work: work), hands: tools.hands,
            settling: isSettledByEventsAlone ? MadeUpEvents(mac: mac, clock: clock) : tools.settling, watcher: tools.watcher,
            stage: stage, poster: tools.poster, settings: HandsSettings(), mark: .plain
        )
        let task = Task { try await loop.run("Do it", pictures: look.pictures) }
        let result = await Task { try await self.finish(task, on: mac) }.result
        await question.end()
        XCTAssertEqual(mac.capture.capturing.count, 0, "nothing is captured once the question is over")
        for display in mac.displays { XCTAssertNil(feed.newest(of: display.id)) }
        return try result.get()
    }

    private func parts(_ mac: MadeUpMac, _ feed: LiveScreen) -> LiveParts {
        let clock = clock
        let tools = HandsTools(
            listing: ElementReader(desktop: mac, now: { clock.now }), hands: MadeUpHands(),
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
}

private struct CountedListing: ElementListing {
    let listing: any ElementListing
    let work: WorkCount

    func begin() async { await listing.begin() }
    func inFront() async -> FrontApp? { await listing.inFront() }
    func judges(_ asksBeforeRisky: Bool) async { await listing.judges(asksBeforeRisky) }
    func read() async throws -> ElementList { try await work.during { try await listing.read() } }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        try await work.during { try await listing.aim(command, on: screens) }
    }
}

@MainActor
final class MadeUpStage: HandsStage {
    private(set) var heard = ""
    /// Called when the companion takes off, on its way to the target.
    var onFlight: (Aim) async -> Void = { _ in }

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
