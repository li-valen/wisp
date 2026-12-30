import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore

/// The person talks to Wisp while a program goes on. It waits, and that costs it nothing.
final class ReflexRestTests: XCTestCase {
    /// The next one comes a second after a hit.
    private struct SlowTargets: MadeUpGame {
        var hits = 0, readyAt = 0.0, isShown = true
        var shapes: [Shape] {
            isShown ? [Shape(box: PixelRect(x: 100 + (hits * 97) % 600, y: 100 + (hits * 61) % 300, width: 60, height: 60), color: .white)] : []
        }
        mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
            guard isShown, shapes[0].box.contains(x: x, y: y) else { return }
            (hits, isShown, readyAt) = (hits + 1, false, now + 1)
        }
        mutating func tick(at now: Double) { if !isShown, now >= readyAt { isShown = true } }
    }

    private func play(talkingFor talk: Double) -> (end: ReflexEnd, world: GameWorld<SlowTargets>) {
        let world = GameWorld(SlowTargets())
        var hasTalked = false
        world.isAllowed = { world in
            guard talk > 0, !hasTalked, world.game.hits == 5, !world.game.isShown, world.time > world.game.readyAt - 0.5 else { return }
            hasTalked = true
            world.game.readyAt += talk
            world.sleep(until: world.time + talk)
        }
        return (world.run("each(130,130)", seconds: 25), world)
    }

    func testTalkingDoesNotEndTheGameAndTakesNoTimeFromIt() {
        let quiet = play(talkingFor: 0), talking = play(talkingFor: 8)
        XCTAssertEqual(quiet.end, .timeIsUp)
        XCTAssertEqual(talking.end, .timeIsUp)
        XCTAssertEqual(Double(talking.world.game.hits), Double(quiet.world.game.hits), accuracy: 1)
        XCTAssertEqual(talking.world.time - quiet.world.time, 8, accuracy: 0.2)
    }
}
