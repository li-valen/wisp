import LiveWatchCore
import os
import WispHandsCore
import XCTest
@testable import ReflexCore

/// What comes up over the window or takes the front from it, with all of `Reflexes` around the program. Nothing is posted.
final class ReflexAroundTests: XCTestCase {
    private struct Opener<Game: MadeUpGame>: ReflexOpening {
        let world: GameWorld<Game>, around: @Sendable () -> ReflexSurroundings, reaches: @Sendable (CGPoint) -> Bool
        func getReady() {}
        func open(_ place: ReflexPlace, _ way: ReflexWay) async throws -> ReflexScene { ReflexScene(area: world.area, eyes: world, around: around, reaches: reaches) }
    }

    private func run<Game>(
        _ script: String, on world: GameWorld<Game>, _ poster: Posted, reaches: @escaping @Sendable (CGPoint) -> Bool = { _ in false }, _ around: @escaping @Sendable () -> ReflexSurroundings
    ) async -> ReflexReport {
        let app = FrontApp(name: "Chrome", bundleID: "com.google.Chrome", window: "Game", frame: CGRect(x: 0, y: 0, width: 800, height: 500), pid: 7, windowNumber: 3)
        let screen = ScreenFrame(number: 1, pixelWidth: 800, pixelHeight: 500, frame: CGRect(x: 0, y: 0, width: 800, height: 500))
        poster.onPost = { event in if case let .buttonDown(_, point, _) = event { try? world.click(Int(point.x), Int(point.y)) } }
        return await Reflexes(opener: Opener(world: world, around: around, reaches: reaches), reader: world, clock: world).run(
            ReflexOrder(seconds: 60, words: "x", script: script), at: ReflexPlace(app: app, screen: screen, seen: nil, list: ElementList(app: app, elements: [])),
            ReflexWay(gate: InputGate(poster: poster), rest: HandsRest())
        )
    }

    /// A question of macOS floats over the window, and only counts where something is clicked. "Allow" must not get even one click.
    func testNothingIsClickedOnWhatFloatsOverIt() async {
        let poster = Posted(), dialog = CGRect(x: 300, y: 150, width: 200, height: 150)
        let report = await run("each(\"white\")", on: GameWorld(AimGame()), poster) { ReflexSurroundings(floating: [dialog]) }
        XCTAssertEqual(report.end, .refused(.covered))
        XCTAssertEqual(poster.events, [])
    }

    /// The watch beside the program looks every tenth of a second, and later while it waits for the controls. Until then a whole text would go to somebody else.
    func testNoLetterGoesOutOnceAnotherAppIsInFront() async {
        let poster = Posted()
        let report = await run("type(\"hello\");pause(0.05);type(\"\(String(repeating: "word ", count: 40))\\n\")", on: GameWorld(AimGame()), poster) { [unowned poster] in
            ReflexSurroundings(refusal: poster.events.count >= 5 ? .notInFront : nil)
        }
        XCTAssertEqual(report.end, .refused(.notInFront))
        XCTAssertEqual(poster.events.count, 5)
    }

    /// Forty numbers, 3 ms apart, below the invisible window of an app that lets clicks through.
    func testABurstAsksRarelyAndNobodyWithinIt() async {
        let world = GameWorld(OrderGame(from: 40, to: 40)), poster = Posted(), looks = OSAllocatedUnfairLock(initialState: 0), asked = OSAllocatedUnfairLock(initialState: [Int]())
        let report = await run("order()", on: world, poster, reaches: { [unowned poster] _ in asked.withLock { $0.append(poster.events.count) }; return true }) {
            looks.withLock { $0 += 1 }
            return ReflexSurroundings(floating: [CGRect(x: 0, y: 40, width: 800, height: 200)])
        }
        XCTAssertGreaterThan(report.clicks, 40)
        XCTAssertLessThan(looks.withLock { $0 }, 25, "by the program and by the watch beside it")
        XCTAssertGreaterThan(asked.withLock { $0.count }, 10)
        XCTAssertTrue(asked.withLock { $0 }.allSatisfy { $0 % 3 == 0 && $0 < 9 || $0 >= 120 }, "before the first click of the burst, or after its last: \(asked.withLock { $0 })")
    }

    /// The next board has a number in the same place half a second later.
    func testTheNextBurstDoesNotLiveOnOldAnswers() {
        let world = GameWorld(AimGame()), place = CGPoint(x: 100, y: 100), asked = OSAllocatedUnfairLock(initialState: 0)
        let around = ReflexSurroundings(floating: [CGRect(x: 0, y: 40, width: 800, height: 200)])
        let lookout = ReflexLookout(ReflexScene(area: world.area, eyes: world, around: { around }, reaches: { _ in asked.withLock { $0 += 1 }; return true }), world)
        lookout.getReady(for: [place])
        world.sleep(until: world.time + 0.45)
        lookout.getReady(for: [place])
        world.sleep(until: world.time + 0.1)
        XCTAssertNil(lookout.refusal(at: place))
        XCTAssertEqual(asked.withLock { $0 }, 2, "nobody is asked within the burst")
    }
}
