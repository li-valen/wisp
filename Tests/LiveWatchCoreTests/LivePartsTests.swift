import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// The parts put together, for what is not about a single task. Those are in Tests/LiveWatchTests/Whole.
@MainActor
final class LivePartsTests: XCTestCase {
    private let clock = VirtualClock()
    private let log = CallLog()
    private let display = SendGateScene.large()
    private let blank = GrayImage.plain(width: 640, height: 400)
    private lazy var feed = FakeFeed(displays: [display])

    private func parts() -> LiveParts {
        let tools = HandsTools(
            listing: FakeListing(log: log), hands: NoHands(), settling: FakeEventSettling(log: log, clock: clock),
            watcher: NoWatcher(), poster: NoPoster()
        )
        return LiveParts(feed: feed, tools: tools, clock: clock) { .zero }
    }

    func testTheEndOfAnOldQuestionLeavesTheNewOneAlone() async throws {
        let live = parts()
        let frame = feed.show(blank, on: display, at: clock.now)
        let first = try await live.begin()
        await live.open(with: try FirstLook([frame], pointer: .zero), memory: .kept)
        let second = try await live.begin()
        await live.open(with: try FirstLook([frame], pointer: .zero), memory: .kept)
        await live.end(first)
        await live.end(first)
        XCTAssertEqual(feed.holdCount, 1)
        let during = await live.gate.picture(number: 1)
        XCTAssertNotNil(during)
        await live.end(second)
        XCTAssertEqual(feed.holdCount, 0)
        let after = await live.gate.picture(number: 1)
        XCTAssertNil(after, "no picture is kept")
    }

    func testWithoutAFeedNothingIsHeld() async throws {
        let live = parts()
        feed.fail(.notAllowed)
        do {
            _ = try await live.begin()
            XCTFail("it is not allowed")
        } catch {
            XCTAssertEqual(error as? LiveFeedError, .notAllowed)
        }
        XCTAssertEqual(feed.holdCount, 0)
    }

    func testAFirstLookHasEveryDisplayThatIsThere() async throws {
        let (second, third) = (SendGateScene.large(id: 2, x: 1920), SendGateScene.large(id: 3, x: 3840))
        feed.connect([display, second, third])
        let live = parts()
        for screen in [third, second, display] { feed.show(blank, on: screen, at: clock.now) }
        let all = try await live.look(seenAfter: clock.now, pointer: CGPoint(x: 2000, y: 10))
        XCTAssertEqual(all.pictures.map(\.screen), [second.numbered(1), display.numbered(2), third.numbered(3)])
        feed.connect([])
        do {
            _ = try await live.look(seenAfter: clock.now, pointer: .zero)
            XCTFail("nothing is there")
        } catch {
            XCTAssertEqual(error as? LiveFeedError, .off)
        }
    }

    func testClaudeGetsAPartUnderItsOwnNumber() async throws {
        let live = parts()
        let frame = feed.show(blank, on: display, at: clock.now)
        let first = try FirstLook([frame], pointer: .zero)
        await live.open(with: first, memory: .kept)
        feed.show(blank.painting(PixelRect(x: 300, y: 200, width: 20, height: 20), shade: 0), on: display, at: clock.now)
        let claude = NotingBrain()
        let brain = live.brain(claude)
        for number in 1...2 {
            // The next look is taken after the turn before it went out, as the hands and the head start do.
            let pictures = number == 1 ? first.pictures : try await live.gate.pictures(of: 1)
            XCTAssertEqual(pictures.map(\.screen), [display.numbered(1)], "the hands know no other screen")
            let look = ScreenLook(
                pictures: pictures, screens: [display.numbered(1)], list: ElementList(app: nil, elements: [], isCut: true)
            )
            _ = try await brain.reply(to: HandsTurn(
                number: number, request: "Do it", look: look, results: [StepResult(number: 1, status: .ok)],
                earlier: [TurnRecord(message: "a", reply: "b")]
            ))
        }
        XCTAssertEqual(live.origins.keys.sorted(), [2], "what it draws in the part belongs on screen 1")
        let turns = await claude.turns
        XCTAssertEqual(turns.map { $0.look.pictures.map(\.screen.number) }, [[1], [2]])
        XCTAssertEqual(turns.map(\.number), [1, 2])
        for turn in turns {
            XCTAssertEqual(turn.request, "Do it")
            XCTAssertEqual(turn.look.screens, [display.numbered(1)])
            XCTAssertTrue(turn.look.list.isCut)
            XCTAssertEqual(turn.results.count, 1)
            XCTAssertEqual(turn.earlier.count, 1)
        }
    }
}

private actor NotingBrain: HandsBrain {
    private(set) var turns: [HandsTurn] = []

    func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> {
        turns.append(turn)
        return AsyncThrowingStream { $0.finish() }
    }
}

private struct NoHands: HandsActing {
    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect { .done }
}

private struct NoPoster: EventPosting {
    func post(_ event: InputEvent) throws {}
}

@MainActor
private final class NoWatcher: StopWatching {
    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) {}
    func stop() {}
}
