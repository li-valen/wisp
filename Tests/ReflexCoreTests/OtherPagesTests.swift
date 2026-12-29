import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore

/// What usual pages have beside the game itself: counters, buttons at the end of a row, "Try again".
final class OtherPagesTests: XCTestCase {
    private func words(_ all: [(String, Int)], from x: Int = 0) -> [SeenWords] {
        all.enumerated().map { SeenWords($1.0, PixelRect(x: x + $0 * 60, y: 0, width: 20, height: $1.1)) }
    }

    func testTheBoardIsWhatCountsFromOneInOneSize() {
        let board = words([("2", 30), ("1", 28), ("3", 30), ("4", 31)]), others = words([("4", 12), ("0", 12), ("3", 12)], from: 400)
        let found = NumberBoard.find(in: others + board)
        XCTAssertTrue(found.isRow)
        XCTAssertEqual(found.numbers.map(\.text), ["1", "2", "3", "4"])
        XCTAssertFalse(NumberBoard.find(in: words([("4", 60)]) + others).isRow, "a score is none")
    }

    func testTheOneNumberThatNobodyCouldReadIsTheOneThatIsMissing() {
        let seen = words([("2", 30), ("4", 30), ("1", 30)]), unread = PixelRect(x: 300, y: 0, width: 20, height: 30)
        XCTAssertEqual(NumberBoard.missing(in: seen, [unread, PixelRect(x: 500, y: 0, width: 90, height: 12)]), SeenWords("3", unread))
        XCTAssertNil(NumberBoard.missing(in: words([("2", 30), ("5", 30), ("1", 30)]), [unread]), "two are missing")
        XCTAssertNil(NumberBoard.missing(in: seen, [unread, unread]), "nobody knows which")
    }

    func testCountersBesideABoardAreNotClicked() {
        var game = OrderGame(from: 4, to: 14)
        game.hasCounters = true
        let world = GameWorld(game)
        world.run("order()")
        XCTAssertEqual(world.game.rounds, 11)
        XCTAssertEqual(world.game.strikes, 0)
        XCTAssertEqual(world.clicks.count, (4...14).reduce(0, +) + 11)
    }

    func testAGameIsOverWhenItOffersToBeginAnew() {
        let world = GameWorld(OrderGame(from: 4, to: 12))
        XCTAssertEqual(world.run("order()"), .quiet)
        XCTAssertEqual(world.game.rounds, 9)
        XCTAssertLessThan(world.time - (world.clicks.last?.at ?? 0), 1.5)
    }

    /// A picture from just before the page has drawn shows the same board once more. No click was lost.
    func testABoardThatIsNotDrawnYetIsNotClickedAgain() {
        let world = GameWorld(SlowToDraw(OrderGame(from: 4, to: 20)))
        XCTAssertEqual(world.run("order()"), .quiet)
        XCTAssertEqual(world.game.game.rounds, 17)
        XCTAssertEqual(world.game.game.strikes, 0)
        XCTAssertEqual(world.clicks.count, (4...20).reduce(0, +) + 17, "each number once, and each button")
        XCTAssertLessThan(world.time, 6, "it goes on as quickly as it began")
    }

    /// Numbers that do not count from 1, on a page that says something about itself and on one that does not. Both are played, the odd ones after a second look.
    func testNumbersThatDoNotCountFromOneAreClickedInOrderToo() {
        struct Prices: MadeUpGame {
            var left = [12, 7, 30, 19], order: [Int] = []
            var shapes: [Shape] { left.enumerated().map { Shape(box: PixelRect(x: 60 + $0 * 150, y: 180, width: 60, height: 48), color: .tile, text: "\($1)", isButton: true) } }
            mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
                guard let index = shapes.firstIndex(where: { $0.box.contains(x: x, y: y) }) else { return }
                order.append(left[index])
            }
        }
        for trip in [nil, 0.004, 0.04] {
            let world = GameWorld(Prices())
            world.trip = trip
            world.run("order()", seconds: 4)
            XCTAssertEqual(world.game.order.prefix(4), [7, 12, 19, 30], "\(trip ?? -1)")
        }
    }

    /// A target that looks different after the first hit: Claude has to look again soon, and not when the time is up.
    func testNobodyWaitsLongIfNothingComesAfterTheFirstHit() {
        struct Changed: MadeUpGame {
            var hits = 0
            var shapes: [Shape] { [Shape(box: PixelRect(x: hits == 0 ? 350 : 100, y: 180, width: 60, height: 60), color: hits == 0 ? .white : .scarlet)] }
            mutating func pressed(_ x: Int, _ y: Int, at now: Double) { hits += 1 }
        }
        let world = GameWorld(Changed())
        XCTAssertEqual(world.run("each(380,210)"), .quiet)
        XCTAssertEqual(world.clicks.count, 1)
        XCTAssertLessThan(world.time, 3.5)
    }

    /// The numbers stay on the tiles in the first round, so what is left of it looks like a board without its 1.
    func testWhatIsLeftOfABoardIsNoNewBoard() {
        let done = words([("1", 30), ("2", 30), ("3", 30), ("4", 30)]), wrong = SeenWords("1", PixelRect(x: 700, y: 400, width: 9, height: 24))
        XCTAssertEqual(NumberBoard.left(of: done, in: Array(done.dropFirst()) + [wrong]).map(\.text), ["2", "3", "4"])
        XCTAssertEqual(NumberBoard.left(of: done, in: done).count, 4)
        XCTAssertEqual(NumberBoard.left(of: done, in: words([("3", 30), ("1", 30), ("2", 30), ("5", 30), ("4", 30)])).count, 0, "another board")
        XCTAssertEqual(NumberBoard.left(of: [], in: done).count, 0)
    }

    func testAPageThatDrawsInPartsIsPlayedWithoutAMistake() {
        let world = GameWorld(DrawsInParts(OrderGame(from: 4, to: 20)))
        XCTAssertEqual(world.run("order()"), .quiet)
        XCTAssertEqual(world.game.game.rounds, 17)
        XCTAssertEqual(world.game.game.strikes, 0)
        XCTAssertEqual(world.clicks.count, (4...20).reduce(0, +) + 17)
    }

    /// The page says what stood there before, and then the picture stands still.
    func testABoardIsReadAgainIfThePageSaidWhatStoodThereBefore() {
        let world = GameWorld(OrderGame(from: 4, to: 14))
        world.trip = 0.004
        var before: [SeenWords] = [], isOld = true
        world.lie = { words in
            defer { (before, isOld) = (words, !isOld) }
            return isOld && !before.isEmpty ? before : words
        }
        XCTAssertEqual(world.run("order()"), .quiet)
        XCTAssertEqual(world.game.rounds, 11)
        XCTAssertEqual(world.game.strikes, 0)
    }

    /// The clicks on the first board were lost, so the next ones wait for the page, one after the other. Once it is well again they need not.
    func testIsQuickAgainOnceThePageIs() {
        var game = OrderGame(from: 4, to: 16)
        game.deafFor = 0.25
        let world = GameWorld(game)
        XCTAssertEqual(world.run("order()"), .quiet)
        XCTAssertEqual(world.game.rounds, 13)
        XCTAssertEqual(world.game.strikes, 0)
        let last = world.clicks.suffix(16).map(\.at)
        XCTAssertLessThan((last.last ?? 1) - (last.first ?? 0), 0.06)
    }

    /// Pictures go on coming then, although nothing of the game does.
    func testAGameIsOverAlsoWhileAnAdMovesBesideIt() {
        let world = GameWorld(BesideAnAd(OrderGame(from: 4, to: 12)))
        XCTAssertEqual(world.run("order()"), .quiet)
        XCTAssertEqual(world.game.game.rounds, 9)
        XCTAssertEqual(world.game.game.strikes, 0)
        XCTAssertLessThan(world.time - (world.clicks.last?.at ?? 0), 2)
    }

    /// The whole row changes when something gets free, and its middle is no button.
    func testTheButtonOfARowIsClickedAndNotItsMiddle() {
        let row = PixelRect(x: 60, y: 160, width: 680, height: 60), button = PixelRect(x: 610, y: 172, width: 110, height: 36)
        var game = LaterGame(Shape(box: button, color: .leaf, text: "Take it"), at: 2, always: [Shape(box: row, color: .tile, text: "Thursday 9:30")])
        game.paler = row
        let world = GameWorld(game)
        XCTAssertEqual(world.run("click(change([40,60,740,380]))"), .finished(say: nil))
        XCTAssertNotNil(world.game.pressedAt)
        XCTAssertEqual(world.game.others, 0)
    }

    func testTheSameSquareInTwoRoundsIsSeenTwice() {
        var game = LightsGame(7)
        game.isAlwaysTheSame = true
        let world = GameWorld(game)
        world.run("repeat()")
        XCTAssertEqual(world.game.level, 7)
        XCTAssertFalse(world.game.isLost)
    }

    /// On a busy Mac a picture shows something that was long ago.
    func testLightsAreRightWithLatePicturesToo() {
        for capture in [0.05, 0.16] {
            let world = GameWorld(LightsGame(9))
            world.capture = capture
            world.run("repeat()")
            XCTAssertEqual(world.game.waits.count, 9, "\(capture)")
            XCTAssertFalse(world.game.isLost)
        }
    }

    /// Where there is only the ground, Claude has copied the place of an example. It hears of that at once and can look again.
    func testAPlaceWithNothingAtItIsAMistakeInTheProgram() {
        let world = GameWorld(AimGame())
        XCTAssertEqual(world.run("each(40,60)"), .broken("RangeError"))
        XCTAssertEqual(world.clicks.count, 0)
    }

    func testLettersThatAreStillComingInAreNoNewNumber() {
        var game = RecallGame(8)
        game.isBusy = true
        let world = GameWorld(game)
        XCTAssertEqual(world.run("recall()"), .quiet)
        XCTAssertEqual(world.game.rounds, 8)
        XCTAssertEqual(world.keys.count, (1...8).reduce(0, +) + 8)
    }

    func testANumberThatHoldsTheLastOneIsANewOne() {
        var game = RecallGame(8)
        (game.isGrowing, game.isBusy) = (true, true)
        let world = GameWorld(game)
        world.run("recall()")
        XCTAssertEqual(world.game.rounds, 8)
    }

    func testALongTextIsTypedToItsEnd() {
        let world = GameWorld(RecallGame(1)), text = String(repeating: "The ferry leaves at six. ", count: 12)
        world.run("type(\"\(text)\")")
        XCTAssertEqual(world.keys.joined(), text)
    }

    /// Now and then a picture is more than half a second late. What was typed is not typed again because of that, and the button is found also if no other comes.
    func testNumbersAreKeptWithLatePicturesToo() {
        for every in 2...6 {
            var game = RecallGame(8)
            game.isBusy = true
            let world = GameWorld(game)
            world.isSlow = (every, 0.7)
            XCTAssertEqual(world.run("recall()"), .quiet)
            XCTAssertEqual(world.game.rounds, 8, "\(every)")
            XCTAssertEqual(world.keys.count, (1...8).reduce(0, +) + 8, "\(every)")
        }
    }

    /// The same moment can be too early once and late enough the next time.
    func testAMomentThatWasLuckIsNotKept() {
        var ready = ReadyTime()
        ready.wasDropped(at: 0.28)
        ready.hasWorked(at: 0.3175, after: 0.02)
        ready.wasDropped(at: 0.31749)
        ready.hasWorked(at: 0.4675, after: 0.02)
        XCTAssertEqual(ready.next, 0.3925, accuracy: 0.001)
    }

    func testTypesWhatWasShownOnceItHasGone() {
        let world = GameWorld(RecallGame(8))
        XCTAssertEqual(world.run("recall()"), .quiet)
        XCTAssertEqual(world.game.rounds, 8)
        XCTAssertLessThan(world.game.rests.max() ?? 1, 0.1, "\(world.game.rests)")
    }
}
