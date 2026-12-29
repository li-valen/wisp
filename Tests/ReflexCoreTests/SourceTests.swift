import LiveWatchCore
import XCTest
@testable import ReflexCore

/// The page itself and the picture as two ways to read: which one is used, when it is left, and when it comes back.
final class SourceTests: XCTestCase {
    private func order(_ trip: Double?, painted: Bool = false, to last: Int = 16, _ change: (GameWorld<OrderGame>) -> Void = { _ in }) -> GameWorld<OrderGame> {
        var game = OrderGame(from: 4, to: last)
        game.isPainted = painted
        let world = GameWorld(game)
        world.trip = trip
        change(world)
        world.run("order()")
        return world
    }

    private func choice(_ world: GameWorld<OrderGame>) -> SourceChoice? { world.last?.words.choices[.numbers] }

    func testReadsTheFirstBoardBothWaysAndGoesOnWithTheQuickerOne() {
        for (trip, quicker) in [(0.004, SourceChoice.Source.other), (0.030, .picture)] {
            let world = order(trip)
            XCTAssertEqual(world.game.rounds, 13)
            XCTAssertEqual(world.game.strikes, 0)
            XCTAssertEqual(choice(world)?.current, quicker, "a trip of \(trip) s against 9 ms")
            XCTAssertEqual(choice(world)?.seconds[.picture] ?? 0, 0.009, accuracy: 0.001)
            XCTAssertEqual(choice(world)?.seconds[.other] ?? 0, trip, accuracy: 0.001)
        }
    }

    func testAnswersThatNeverComeCostNothing() {
        let without = order(nil), slow = order(3)
        XCTAssertEqual(slow.game.rounds, 13)
        XCTAssertLessThan((slow.clicks.last?.at ?? 99) - (without.clicks.last?.at ?? 0), 0.35, "the patience of the first board, once for numbers and once for lines")
    }

    func testAPageThatSaysNothingIsLeftToThePicture() {
        let world = order(nil)
        XCTAssertEqual(world.game.rounds, 13)
        XCTAssertLessThan(world.asked, 6, "and not asked at every board")
    }

    /// Numbers on a canvas: the page names only its button.
    func testNumbersThatThePageDoesNotKnowAreReadInThePicture() {
        let world = order(0.004, painted: true)
        XCTAssertEqual(world.game.rounds, 13)
        XCTAssertEqual(world.game.strikes, 0)
        XCTAssertEqual(choice(world)?.current, .picture)
    }

    func testPlacesWhereThePictureShowsNothingAreNotBelieved() {
        let world = order(0.004) { world in
            world.lie = { words in words.map { SeenWords($0.text, PixelRect(x: $0.box.x, y: 432, width: 20, height: 20)) } }
        }
        XCTAssertEqual(world.game.rounds, 13)
        XCTAssertEqual(world.game.strikes, 0)
    }

    func testLeavesThePageInTheMiddleWhenItGoesWrongAndComesBack() {
        let world = order(0.004, to: 40) { world in
            world.lie = { [unowned world] words in
                switch world.game.count {
                case 10...12: return []  // it has become empty
                case 20...22: return words.map { SeenWords($0.text, PixelRect(x: 700, y: 436, width: 20, height: 20)) }
                default: return words
                }
            }
        }
        XCTAssertEqual(world.game.rounds, 37)
        XCTAssertEqual(world.game.strikes, 0)
        XCTAssertEqual(choice(world)?.current, .other, "it was right and quicker again")
    }

    /// A picture that comes half a second late holds nobody up who can ask the page, and nobody clicks twice on what may be gone.
    func testAskThePageWhenThePictureIsLate() {
        let quick = order(0.004, to: 30), late = order(0.004, to: 30) { $0.isSlow = (7, 0.45) }, blind = order(nil, to: 30) { $0.isSlow = (7, 0.45) }
        for (name, world) in [("quick", quick), ("late", late), ("blind", blind)] {
            XCTAssertEqual(world.game.rounds, 27, name)
            XCTAssertEqual(world.game.strikes, 0)
            XCTAssertEqual(world.clicks.count, (4...30).reduce(0, +) + 27, "\(name): each of them once")
        }
        XCTAssertLessThan((late.clicks.last?.at ?? 99) - (quick.clicks.last?.at ?? 0), 2)
        XCTAssertGreaterThan((blind.clicks.last?.at ?? 0) - (late.clicks.last?.at ?? 99), 1)
    }

    func testAPageThatHasBecomeSlowIsLeft() {
        let world = order(0.004, to: 24) { world in
            world.lie = { [unowned world] words in
                world.trip = world.game.count > 12 ? 0.2 : 0.004
                return words
            }
        }
        XCTAssertEqual(world.game.rounds, 21)
        XCTAssertEqual(choice(world)?.current, .picture)
    }

    func testAClickWithoutEffectIsHeldAgainstWhoeverSaidIt() {
        var choice = SourceChoice()
        choice.compared(.same, picture: 0.009, other: 0.004)
        XCTAssertEqual(choice.current, .other)
        choice.failed(.other)
        XCTAssertEqual(choice.current, .picture)
        choice.failed(.other)
        XCTAssertEqual(choice.current, .picture, "it was not the one in use")
        choice.compared(.same, picture: 0.009, other: 0.004)
        XCTAssertEqual(choice.current, .picture, "once is chance")
        choice.compared(.same, picture: 0.009, other: 0.004)
        XCTAssertEqual(choice.current, .other)
    }

    /// The page knows the letters exactly. The recognizer takes a 7 for a 1.
    func testThePageIsRightAboutLettersThatTheRecognizerMistakes() {
        let shapes = [Shape(box: PixelRect(x: 100, y: 100, width: 48, height: 48), color: .tile, text: "7"), Shape(box: PixelRect(x: 200, y: 100, width: 48, height: 48), color: .tile, text: "2")]
        let picture = Painter.picture(shapes, on: .ground, PixelRect(x: 0, y: 0, width: 400, height: 300), at: 0, serial: 1)
        let page = shapes.map { SeenWords($0.text, $0.box) }, wrong = [SeenWords("1", shapes[0].box), page[1]]
        XCTAssertEqual(WordEyes.verdict(.numbers, picture: wrong, other: page, in: picture), .onlyOther)
        XCTAssertEqual(WordEyes.verdict(.numbers, picture: page, other: page, in: picture), .same)
        XCTAssertEqual(WordEyes.verdict(.numbers, picture: page, other: [page[0]], in: picture), .onlyPicture, "one is missing in the page")
        XCTAssertEqual(WordEyes.verdict(.numbers, picture: page, other: [], in: picture), .onlyPicture)
    }

    func testAnswersComeOnAThreadOfTheirOwn() {
        let clock = RealClock(), eyes = AskedAgain(clock: clock) { Thread.sleep(forTimeInterval: 0.02); return [SeenWords("a", PixelRect(x: 0, y: 0, width: 5, height: 5))] }
        let first = eyes.ask()
        XCTAssertNil(eyes.answer(to: first, until: clock.now()))
        XCTAssertEqual(eyes.answer(to: first, until: clock.now() + 2)?.words?.count, 1)
        XCTAssertNotNil(eyes.answer(to: eyes.ask(), until: clock.now() + 2))
        eyes.close()
        XCTAssertNil(eyes.answer(to: eyes.ask(), until: clock.now() + 0.2))
    }
}

struct RealClock: ReflexClock {
    func now() -> Double { ProcessInfo.processInfo.systemUptime }
    func sleep(until moment: Double) { Thread.sleep(forTimeInterval: max(0, moment - now())) }
}
