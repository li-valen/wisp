import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import WispHandsFakes
import XCTest
@testable import Wisp

/// Three wrappers lie between the loop and the real hands: `GuardedHands`, `NotingHands`, and the one of the live view. A fourth is around the person's own
/// short commands. What they do not pass on is missed by nobody, but the hands then take the person's mouse without asking.
@MainActor
final class HandsWrapperTests: XCTestCase {
    /// Notes what it is told, and needs the person's hands as often as a test says.
    private final class AskedHands: HandsActing, @unchecked Sendable {
        private let lock = NSLock()
        private var notes: [String] = []
        private var waits: Int

        init(waits: Int = 0) { self.waits = waits }

        var all: [String] { lock.withLock { notes } }
        func note(_ words: String) { lock.withLock { notes.append(words) } }

        func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
            lock.withLock { notes.append("not asked") }
            return .done
        }

        func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
            try lock.withLock {
                notes.append("may take front: \(mayTakeFront)")
                if waits > 0 {
                    waits -= 1
                    throw NeedsHands()
                }
            }
            return .opened(7)
        }

        func giveFront(to app: WispHandsCore.FrontApp) async { lock.withLock { notes.append("front to \(app.name)") } }
        func takeKeys(through gate: InputGate) async throws -> Bool {
            lock.withLock { notes.append("keys") }
            return false
        }
        func comeForward() async { lock.withLock { notes.append("come forward") } }
        func bringIntoSight(_ element: ElementID, through gate: InputGate) async throws -> Bool {
            lock.withLock { notes.append("\(element) into sight") }
            return true
        }
        func others(reachedBy command: HandCommand, at aim: Aim) async -> [WispHandsCore.FrontApp]? {
            lock.withLock { notes.append("others") }
            return [WispHandsCore.FrontApp(name: "Terminal", bundleID: "")]
        }
    }

    private let click = HandCommand.click(.element(ElementID(1)))
    private let aim = Aim(context: ActionContext(kind: .button, name: "Send"))

    private func tools(_ hands: AskedHands, _ note: @escaping @MainActor @Sendable (HandsNews) -> Void = { _ in }) -> HandsTools {
        let noted = NotedHands()
        let person = Person(quiet: { .seconds(3) }, sinceInput: { .zero }, sinceScroll: { .zero }, sinceSwitch: { .zero }, clipboard: { 5 })
        return HandsTools(
            listing: noted, hands: hands, settling: noted, watcher: noted.watcher, poster: noted, person: person, clickedWisp: { hands.note("clicked Wisp") },
            letsStay: { hands.note("may stay") }
        ).guarded { _, _, _ in nil }.noting(note)
    }

    func testItGetsThroughAllWrappers() async throws {
        let hands = AskedHands(), gate = InputGate(poster: NotedHands())
        let live = LiveParts(feed: FakeFeed(), tools: tools(hands), pointer: { .zero }).tools
        for mayTakeFront in [true, false] {
            let effect = try await live.hands.perform(click, aim: aim, mayTakeFront: mayTakeFront, through: gate)
            XCTAssertEqual(effect, .opened(7))
        }
        await live.hands.giveFront(to: WispHandsCore.FrontApp(name: "Pages", bundleID: ""))
        await live.hands.comeForward()
        live.clickedWisp()
        live.letsStay()
        let others = await live.hands.others(reachedBy: click, at: aim)
        XCTAssertEqual(others?.map(\.name), ["Terminal"])
        let hasKeys = try await live.hands.takeKeys(through: gate)
        XCTAssertFalse(hasKeys)
        let isInSight = try await live.hands.bringIntoSight(ElementID(3), through: gate)
        XCTAssertTrue(isInSight)
        XCTAssertEqual(hands.all, ["may take front: true", "may take front: false", "front to Pages", "come forward", "clicked Wisp", "may stay", "others", "keys", "e3 into sight"])
        XCTAssertEqual([live.person.clipboard(), Int(live.person.quiet() / .seconds(1))], [5, 3])
    }

    func testAStepThatWasPostponedStandsInTheTraceOnce() async throws {
        let log = TaskLog(), hands = tools(AskedHands(waits: 2)) { log.note($0) }.hands, gate = InputGate(poster: NotedHands())
        for _ in 0..<2 {
            do {
                _ = try await hands.perform(click, aim: aim, mayTakeFront: false, through: gate)
                XCTFail("it has to wait")
            } catch { XCTAssertEqual(error as? NeedsHands, NeedsHands()) }
        }
        XCTAssertFalse(log.trace.hasDone)
        _ = try await hands.perform(click, aim: aim, mayTakeFront: true, through: gate)
        log.end(.stopped(.app))
        let note = try XCTUnwrap(log.note)
        XCTAssertTrue(note.contains("\n1. click \"Send\": done\n</"), note)
    }
}
