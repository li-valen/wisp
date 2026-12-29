import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore

/// A button that turns into another one while the clicks go on, in the same place and the same color.
final class ReflexUnreadTests: XCTestCase {
    private struct TurningButton: MadeUpGame {
        let next: String
        var pages = 0, hits = 0
        var shapes: [Shape] { [Self.button(pages < 6 ? "Next" : next), Shape(box: PixelRect(x: 30, y: 60 + pages * 12, width: 200, height: 70), color: .scarlet)] }
        mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
            guard Self.button("").box.contains(x: x, y: y) else { return }
            if pages < 6 { pages += 1 } else { hits += 1 }
        }
    }

    private func run(_ script: String, _ next: String) -> (end: ReflexEnd, game: TurningButton) {
        let world = GameWorld(TurningButton(next: next)), poster = Posted()
        poster.onPost = { event in if case let .buttonDown(_, point, _) = event { try? world.click(Int(point.x), Int(point.y)) } }
        let screen = ScreenFrame(number: 1, pixelWidth: 800, pixelHeight: 500, frame: CGRect(x: 0, y: 0, width: 800, height: 500))
        let app = FrontApp(name: "Chrome", bundleID: "com.google.Chrome", window: "Game", pid: 7, windowNumber: 3)
        let hands = GateHands(ReflexWay(gate: InputGate(poster: poster), rest: HandsRest()), screen: screen, area: world.area, app: app, fence: ReflexFence(), clock: world)
        let parts = ReflexParts(clock: world, eyes: world, reader: world, others: world, hands: hands, isAllowed: hands.checkIsAllowed)
        guard let reflex = Reflex(parts, area: world.area, given: world.newest, seconds: 20), let program = ReflexScript(reflex) else { return (.stopped, world.game) }
        let end = program.run(script) { false }
        world.advance(to: world.time + 0.1)
        return (end, world.game)
    }

    private static let scripts = ["for(;;)click(405,362)", "each(405,342)", "each(\"yellow\")", "for(;;)click(see(\"yellow\"))", "for(;;)click([see(\"yellow\")])", "for(;;)tap(\"Next\")"]

    func testNextThatHasBecomeBuyNowIsNotPressed() {
        for script in Self.scripts.dropLast() {
            let result = run(script, "Buy now")
            XCTAssertEqual(result.game.pages, 6, script)
            XCTAssertEqual(result.game.hits, 0, script)
            XCTAssertEqual(result.end, .refused(.risky(.pay)), script)
        }
        XCTAssertEqual(run(Self.scripts[5], "Buy now").game.hits, 0)
    }

    /// Forty numbers go out 3 ms apart, whoever has read them.
    func testABurstOfNumbersIsNotRead() {
        for script in ["order()", "click(text(\"Start\"));click(numbers())"] {
            let world = GameWorld(OrderGame(from: 40, to: 40))
            world.run(script)
            let burst = Array(world.clicks.dropFirst().prefix(40)).map(\.at)
            XCTAssertEqual(burst.count, 40, script)
            XCTAssertLessThan((burst.last ?? 1) - (burst.first ?? 0), 0.125, script)
        }
    }

    func testAHarmlessOneIs() {
        for script in Self.scripts.dropLast() { XCTAssertGreaterThan(run(script, "Bubble").game.hits, 0, script) }
    }
}
