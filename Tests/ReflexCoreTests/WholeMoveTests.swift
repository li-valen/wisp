import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore

/// Whole games with the lines that Claude is told, on a page, a screen and a clock that are made up: what is clicked, in which order, how often, and how many
/// milliseconds are the program's own.
final class WholeMoveTests: XCTestCase {
    func testHitsThirtyTargetsOnceEach() {
        let world = GameWorld(AimGame())
        let end = world.run("each(380,210)")
        XCTAssertEqual(end, .quiet)
        XCTAssertEqual(world.game.hits, 31)
        XCTAssertEqual(world.game.misses, 0)
        XCTAssertEqual(world.clicks.count, 31, "each of them once, and not the button that would begin anew")
        // A frame, the capture and the input: the program itself adds nothing.
        XCTAssertLessThan(world.game.times.sorted()[28], 1.0 / 60 + 0.010 + 0.002 + 0.0085)
        XCTAssertLessThan(world.game.times.max() ?? 1, 0.07, "one that comes back to nearly the same place may be the old one for a moment")
        XCTAssertLessThan(world.clicks[30].at - world.clicks[0].at, 1.0)
    }

    func testAnotherShadeOfAGuessedColorWillDo() {
        let world = GameWorld(LaterGame(Shape(box: PixelRect(x: 100, y: 100, width: 80, height: 80), color: .scarlet), at: 1))
        world.run("click(see(\"#ff0000\"))")
        XCTAssertNotNil(world.game.pressedAt)
    }

    func testClicksNumbersInOrderToTheEnd() {
        let world = GameWorld(OrderGame(from: 4, to: 40))
        XCTAssertEqual(world.run("order()"), .quiet)
        XCTAssertEqual(world.game.rounds, 37)
        XCTAssertEqual(world.game.strikes, 0)
        XCTAssertEqual(world.clicks.count, 814 + 37, "each number once, and Start and Continue")
        let whole = (world.clicks.last?.at ?? 99) - world.clicks[0].at
        XCTAssertLessThan(whole, 8, "\(whole)")
        XCTAssertEqual(world.clicks[2].at - world.clicks[1].at, 0.003, accuracy: 0.0005, "nothing is looked at within a burst")
    }

    func testAPageThatTakesOneClickWithEachFrameCostsOneRound() {
        let world = GameWorld(OrderGame(from: 4, to: 20))
        world.isLate = true
        // It takes only the first click of each frame, as if the others came too early.
        world.run("order()", seconds: 200)
        XCTAssertLessThanOrEqual(world.game.strikes, 1)
        XCTAssertEqual(world.game.rounds, 17)
    }

    func testABoardThatFollowsAtOnceIsNotSearchedForAButton() {
        var game = OrderGame(from: 4, to: 12)
        game.hasButtons = false
        let world = GameWorld(game)
        world.run("click(400,300);order()")
        XCTAssertEqual(world.game.rounds, 9)
        XCTAssertLessThanOrEqual(world.readings, 2)
    }

    func testRepeatsTheLights() {
        let world = GameWorld(LightsGame(9))
        XCTAssertEqual(world.run("repeat()"), .quiet)
        XCTAssertFalse(world.game.isLost)
        XCTAssertEqual(world.game.waits.count, 9)
        // From the third round on it knows how many come. A click that came too early costs a moment, now and then.
        let waits = world.game.waits.dropFirst(2)
        XCTAssertLessThan(waits.reduce(0, +) / Double(waits.count), 0.08, "\(waits)")
        XCTAssertLessThan(waits.max() ?? 1, 0.17, "\(waits)")
    }

    /// Clicks that come too early are dropped without a word.
    func testClosesInOnTheMomentFromWhichAPageTakesClicks() {
        for opens in [0.0, 0.2, 0.33] {
            var game = LightsGame(10)
            game.opensAfter = opens
            let world = GameWorld(game)
            world.run("repeat()")
            XCTAssertEqual(world.game.waits.count, 10, "\(opens)")
            XCTAssertFalse(world.game.isLost)
            XCTAssertLessThan(world.game.waits.suffix(3).sorted()[1], 0.07, "\(opens): \(world.game.waits)")
            XCTAssertLessThan(world.game.waits.dropFirst(3).max() ?? 1, 0.17, "\(opens): \(world.game.waits)")
        }
    }

    func testTheSameLightTwiceInARowCountsTwice() {
        var game = LightsGame(4)
        (game.hasBegun, game.row) = (true, [])
        game.lit = 0.25
        let world = GameWorld(LightsGame(6))
        world.run("repeat()")
        XCTAssertEqual(world.game.level, 6)
        XCTAssertFalse(world.game.isLost)
    }

    func testClicksWhenItTurnsGreen() {
        for (goesOn, hasSign) in [(false, false), (true, false), (false, true)] {
            var game = SignalGame()
            (game.goesOn, game.hasSign) = (goesOn, hasSign)
            let world = GameWorld(game)
            XCTAssertEqual(world.run("signal(\"green\")"), .quiet)
            XCTAssertEqual(world.game.times.count, 5, "goes on \(goesOn), sign \(hasSign)")
            XCTAssertEqual(world.game.early, 0)
            XCTAssertLessThan(world.game.times.max() ?? 1, 0.03)
        }
    }

    /// Claude has written it like this, although it does not have to.
    func testAFirstClickBeforeItIsNotDoneTwice() {
        let world = GameWorld(SignalGame())
        world.run("go();click(400,300);signal(\"green\")")
        XCTAssertEqual(world.game.times.count, 5)
        XCTAssertEqual(world.game.early, 0)
    }

    func testAnyLargeChangeIsASignalToo() {
        let world = GameWorld(SignalGame())
        world.run("signal()")
        XCTAssertEqual(world.game.times.count, 5)
        XCTAssertLessThan(world.game.times.max() ?? 1, 0.03)
    }

    func testClicksAButtonWhenItComes() {
        let world = GameWorld(LaterGame(AimGame.button("Skip intro"), at: 3, always: [Shape(box: PixelRect(x: 40, y: 60, width: 300, height: 40), color: .ground, text: "Episode 3")]))
        XCTAssertEqual(world.run("tap(\"Skip\");return \"Skipped.\""), .finished(say: "Skipped."))
        XCTAssertEqual(world.game.others, 0)
        XCTAssertLessThan((world.game.pressedAt ?? 99) - 3, 0.15)
    }

    func testTakesWhateverIsNew() {
        let taken = (0..<6).map { Shape(box: PixelRect(x: 60 + $0 % 3 * 220, y: 80 + $0 / 3 * 120, width: 180, height: 60), color: .tile, text: "9:3\($0)") }
        let free = Shape(box: PixelRect(x: 280, y: 320, width: 180, height: 60), color: .leaf, text: "11:15")
        let world = GameWorld(LaterGame(free, at: 2, always: taken))
        XCTAssertEqual(world.run("click(change([40,60,740,380]))"), .finished(say: nil))
        XCTAssertEqual(world.game.others, 0)
        XCTAssertLessThan((world.game.pressedAt ?? 99) - 2, 0.08)
    }

    /// Whoever changes the words for Claude has to look here.
    func testTheLinesThatClaudeIsToldAreTheseOnes() {
        let words = ReflexPrompt.text(mark: .plain)
        for line in ["each(640,312)", "each(\"red\")", "order()", "repeat()", "signal(\"green\")", "signal()", "recall()", "tap(\"Skip\")", "click(text(\"Skip\"));return \"Skipped.\"", "click(change([200,240,900,500]))"] {
            XCTAssertTrue(words.contains(line), line)
        }
        let example = words.split(separator: "\n").first { $0.hasPrefix("@do reflex") }.map(String.init) ?? ""
        XCTAssertEqual(HandLine.step(in: example), nil, "it is no ordinary step")
    }
}
