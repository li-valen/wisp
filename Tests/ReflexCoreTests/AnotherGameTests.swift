import LiveWatchCore
import XCTest
@testable import ReflexCore

/// The page that says how the last game went, before the first click. Whoever asks for the game again wants another one.
struct AfterAGame<Game: MadeUpGame>: MadeUpGame {
    var game: Game, isOver = true, restarts = 0, saved = 0
    let button: String
    init(_ game: Game, button: String = "Try again") { (self.game, self.button) = (game, button) }
    var ground: PixelColor { isOver ? .ground : game.ground }
    var shapes: [Shape] {
        guard isOver else { return game.shapes }
        return [Shape(box: PixelRect(x: 320, y: 180, width: 120, height: 60), color: .ground, text: "619ms"), Self.button("Save score", 270), Self.button(button, 420)]
    }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        guard isOver else { return game.pressed(x, y, at: now) }
        if Self.button(button, 420).box.contains(x: x, y: y) { (isOver, restarts) = (false, restarts + 1) }
        if Self.button("Save score", 270).box.contains(x: x, y: y) { saved += 1 }
    }
    mutating func tick(at now: Double) { if !isOver { game.tick(at: now) } }
    mutating func cameTooEarly() { if !isOver { game.cameTooEarly() } }
}

/// A game with a button beside it that begins it anew, all of the time.
struct WithARestart<Game: MadeUpGame>: MadeUpGame {
    var game: Game, restarts = 0
    init(_ game: Game) { self.game = game }
    private static var restart: Shape { Shape(box: PixelRect(x: 768, y: 200, width: 30, height: 40), color: .yellow, text: "Restart", isButton: true) }
    var shapes: [Shape] { game.shapes + [Self.restart] }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) { if Self.restart.box.contains(x: x, y: y) { restarts += 1 } else { game.pressed(x, y, at: now) } }
    mutating func tick(at now: Double) { game.tick(at: now) }
}

final class AnotherGameTests: XCTestCase {
    /// Claude knows from the last time where the first target will be, and points there although a score stands in its place.
    func testTargetsAreTakenFromTheNextGameIfTheLastOneIsOver() {
        let world = GameWorld(AfterAGame(AimGame()))
        XCTAssertEqual(world.run("each(380,210)"), .quiet)
        XCTAssertEqual(world.game.restarts, 1)
        XCTAssertEqual(world.game.game.hits, 31)
        XCTAssertEqual(world.game.saved, 0)
        XCTAssertLessThan(world.clicks.first?.at ?? 9, 1, "nobody waits for that")
    }

    func testNumbersAndLightsBeginAnewToo() {
        let numbers = GameWorld(AfterAGame(OrderGame(from: 4, to: 12)))
        XCTAssertEqual(numbers.run("order()"), .quiet)
        XCTAssertEqual(numbers.game.game.rounds, 9)
        XCTAssertEqual(numbers.game.restarts, 1)
        let lights = GameWorld(AfterAGame(LightsGame(4)))
        lights.run("repeat()", seconds: 30)
        XCTAssertEqual(lights.game.game.level, 4)
        XCTAssertEqual(lights.game.restarts, 1)
    }

    func testAGameThatCanBePlayedIsNotBegunAnew() {
        let aim = GameWorld(WithARestart(AimGame(12)))
        aim.run("each(380,210)")
        XCTAssertEqual(aim.game.game.hits, 12)
        XCTAssertEqual(aim.game.restarts, 0)
        let numbers = GameWorld(WithARestart(OrderGame(from: 4, to: 8)))
        numbers.run("order()")
        XCTAssertEqual(numbers.game.game.rounds, 5)
        XCTAssertEqual(numbers.game.restarts, 0)
    }

    /// Once is enough: if that one is over as well, so is the program.
    func testItBeginsAnewOnlyOnce() {
        let world = GameWorld(AfterAGame(AimGame(3)))
        XCTAssertEqual(world.run("each(380,210)"), .quiet)
        XCTAssertEqual(world.game.restarts, 1)
        XCTAssertEqual(world.game.game.hits, 3)
    }

    func testWhatOnlySoundsLikeItIsNotPressed() {
        for button in ["Order again", "Buy again", "New order", "New account", "Over 18", "Sign in again"] {
            XCTAssertFalse(Reflex.beginsAnother(button), button)
            let world = GameWorld(AfterAGame(AimGame(), button: button))
            world.run("each(380,210)", seconds: 6)
            XCTAssertEqual(world.game.restarts, 0, button)
        }
        for button in ["Try again", "Play again", "Restart", "New game", "Start over", "Retry", "Nochmal spielen", "Rejouer", "Replay"] { XCTAssertTrue(Reflex.beginsAnother(button), button) }
    }
}
