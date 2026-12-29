import LiveWatchCore
import XCTest
@testable import ReflexCore

/// What pages do around a game, whichever it is: they take their time after a click, put something else beside it, and end.
final class RestlessPageTests: XCTestCase {
    /// The page behind "Start" is loaded first. Until then the old one stands there.
    func testAPageMayTakeItsTimeAfterStart() {
        for seconds in [0.35, 0.8, 1.8] {
            let lights = GameWorld(Restless(LightsGame(6), startsAfter: seconds))
            lights.run("repeat()")
            XCTAssertEqual(lights.game.game.level, 6, "\(seconds)")
            XCTAssertFalse(lights.game.game.isLost, "\(seconds)")
            let numbers = GameWorld(Restless(OrderGame(from: 4, to: 9), startsAfter: seconds))
            XCTAssertEqual(numbers.run("order()"), .quiet, "\(seconds)")
            XCTAssertEqual(numbers.game.game.rounds, 6, "\(seconds)")
            let recall = GameWorld(Restless(RecallGame(4), startsAfter: seconds))
            recall.run("recall()")
            XCTAssertEqual(recall.game.game.rounds, 4, "\(seconds)")
        }
    }

    /// It comes in two pieces and stays. Nobody clicks on it.
    func testAnAdThatComesLateIsNoLight() {
        for after in [0.05, 0.25, 0.6] {
            let world = GameWorld(Restless(LightsGame(6), adAfter: after))
            world.run("repeat()")
            XCTAssertEqual(world.game.game.level, 6, "\(after)")
            XCTAssertFalse(world.game.game.isLost, "\(after)")
            XCTAssertEqual(world.game.onAd, 0, "\(after)")
        }
    }

    /// "Play" stands on it, and every move presses by itself what leads on.
    func testNobodyBeginsAnotherGameInAnAd() {
        let recall = GameWorld(Restless(RecallGame(4), adAfter: 0.05))
        recall.run("recall()")
        XCTAssertEqual(recall.game.game.rounds, 4)
        XCTAssertEqual(recall.game.onAd, 0)
    }

    func testAnAdThatBlinksIsNoLight() {
        let world = GameWorld(Restless(LightsGame(6), adAfter: 0.2, blinks: true))
        world.run("repeat()")
        XCTAssertEqual(world.game.game.level, 6)
        XCTAssertEqual(world.game.onAd, 0)
    }

    /// Something is put in above it, and then something else: each line stands where another one was, for a moment, and all its letters look the same.
    func testATextThatMovesDownIsNoLight() {
        let world = GameWorld(Restless(LightsGame(6), adAfter: 0.3, isText: true))
        world.run("repeat()")
        XCTAssertEqual(world.game.game.level, 6)
        XCTAssertEqual(world.game.onAd, 0)
    }

    /// Several light up at once.
    func testLightsThatComeTogetherAreClickedInAnyOrder() {
        let world = GameWorld(TilesGame(rounds: 5))
        world.run("repeat()")
        XCTAssertEqual(world.game.round, 5)
        XCTAssertEqual(world.game.wrong, 0)
    }

    /// The board comes with its first tiles turning already, each click lights up all of the board for a moment, and from level to level the tiles get smaller.
    func testABoardThatOnlyChangesHasNotGone() {
        for (turns, flashes) in [(true, false), (false, true), (true, true)] {
            var game = TilesGame(rounds: 7)
            (game.turns, game.flashes, game.getsFiner) = (turns, flashes, true)
            let world = GameWorld(game)
            world.run("repeat()")
            XCTAssertEqual(world.game.round, 7, "turns \(turns), flashes \(flashes)")
            XCTAssertEqual(world.game.wrong, 0, "turns \(turns), flashes \(flashes)")
            XCTAssertEqual(world.game.early, 0, "turns \(turns), flashes \(flashes)")
        }
    }

    /// The board comes with its first square lit already, and that goes out in the same picture in which the text below moves down.
    func testASquareThatGoesOutWithAChangeOfThePageCounts() {
        for after in [0.19, 0.205, 0.22, 0.235, 0.25] {  // the large part of it comes 0.08 s later
            var game = LightsGame(5)
            game.begins = 0
            let world = GameWorld(Restless(game, startsAfter: 0.8, adAfter: after))
            world.run("repeat()")
            XCTAssertEqual(world.game.game.level, 5, "\(after)")
            XCTAssertFalse(world.game.game.isLost, "\(after)")
        }
    }

    /// Not every click arrives on a busy page. It shows which did.
    func testWhatThePageHasNotTakenIsClickedOnceMore() {
        let world = GameWorld(TilesGame(rounds: 5))
        world.isLate = true
        world.run("repeat()")
        XCTAssertEqual(world.game.round, 5)
        XCTAssertEqual(world.game.wrong, 0)
    }

    /// One wrong click, and there is another page. It has buttons where the lights were.
    func testNothingIsClickedOnceTheGameIsOver() {
        for level in 1...4 {
            var game = LightsGame(9)
            game.cheatsAt = level
            let world = GameWorld(Restless(game, adAfter: 0.2))
            XCTAssertEqual(world.run("repeat()"), .quiet, "\(level)")
            XCTAssertTrue(world.game.game.isLost)
            XCTAssertLessThanOrEqual(world.game.game.afterEnd, 4, "\(level)")
        }
    }
}

/// The same game on a page as they are.
struct Restless<Game: MadeUpGame>: MadeUpGame {
    var game: Game
    /// From the first click until the page shows what comes of it.
    var startsAfter = 0.0
    /// From then on until something else appears beside the game.
    var adAfter: Double?
    var blinks = false, isText = false
    private(set) var onAd = 0
    private var first: (x: Int, y: Int, at: Double)?, begunAt: Double?, now = 0.0
    private let ad = PixelRect(x: 610, y: 120, width: 170, height: 260)

    init(_ game: Game, startsAfter: Double = 0, adAfter: Double? = nil, blinks: Bool = false, isText: Bool = false) {
        (self.game, self.startsAfter, self.adAfter, self.blinks, self.isText) = (game, startsAfter, adAfter, blinks, isText)
    }

    var ground: PixelColor { game.ground }
    var shapes: [Shape] {
        if isText { return game.shapes + text }
        guard let adAfter, let begunAt, case let age = now - begunAt - adAfter, age >= 0 else { return game.shapes + title }
        if blinks { return game.shapes + (Int(age / 0.4) % 2 == 0 ? [Shape(box: ad, color: .leaf)] : []) }
        let first = Shape(box: PixelRect(x: ad.x, y: ad.y, width: ad.width, height: 24), color: .sky)
        guard age >= 0.08 else { return game.shapes + [first] }
        return game.shapes + [Shape(box: ad, color: .sky), Shape(box: PixelRect(x: 620, y: 140, width: 60, height: 90), color: .black), Shape(box: PixelRect(x: 700, y: 300, width: 70, height: 30), color: .scarlet, text: "Play")]
    }

    /// Stands there as long as the page is loading, large and where the game will be.
    private var title: [Shape] {
        guard startsAfter > 0, begunAt == nil else { return [] }
        return [Shape(box: PixelRect(x: 250, y: 70, width: 60, height: 60), color: .white), Shape(box: PixelRect(x: 330, y: 70, width: 26, height: 60), color: .white),
                Shape(box: PixelRect(x: 380, y: 180, width: 240, height: 60), color: .ground, text: "Memory test")]
    }

    private var text: [Shape] {
        let age = now - (begunAt ?? .infinity) - (adAfter ?? 0), down = age < 0 ? 0 : age < 0.12 ? 22 : 48
        return (0..<4).flatMap { line in (0..<7).map { Shape(box: PixelRect(x: 620 + $0 * 22, y: 130 + down + line * 48, width: 14, height: 22), color: .white) } }
    }

    mutating func tick(at now: Double) {
        self.now = now
        if let click = first, begunAt == nil, now >= click.at + startsAfter {
            begunAt = now
            game.pressed(click.x, click.y, at: now)
        }
        game.tick(at: now)
    }

    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        if adAfter != nil, begunAt != nil, ad.contains(x: x, y: y) { onAd += 1 }
        guard first != nil else { first = (x, y, now); return }
        if begunAt != nil { game.pressed(x, y, at: now) }
    }
    mutating func typed(_ text: String, at now: Double) { if begunAt != nil { game.typed(text, at: now) } }
    mutating func cameTooEarly() { game.cameTooEarly() }
}

/// Some tiles turn white together, and turn back. Then each of them has to be clicked once.
struct TilesGame: MadeUpGame {
    let rounds: Int
    /// They turn around like cards, the first ones as soon as the board is there.
    var turns = false
    /// All of the board lights up a little with each click.
    var flashes = false
    /// More and smaller ones every other round.
    var getsFiner = false
    private(set) var round = 0, wrong = 0, early = 0
    private static let turning = 0.28, shown = 1.0
    private var chosen: Set<Int> = [], left: Set<Int> = [], showsFrom = Double.infinity, now = 0.0, hasBegun = false, dice = Dice(5), clicks: [Int: Double] = [:], clickedAt = -1.0
    init(rounds: Int) { self.rounds = rounds }

    private var columns: Int { getsFiner ? 3 + round / 2 : 4 }
    private func box(_ index: Int) -> PixelRect {
        let step = 380 / columns
        return PixelRect(x: 200 + index % columns * step, y: 60 + index / columns * step, width: step - 9, height: step - 9)
    }

    /// How white a tile is by now, and how much of it can be seen while it turns.
    private func look(_ index: Int) -> (isWhite: Bool, part: Double) {
        guard chosen.contains(index) else { return (false, 1) }
        let turning = turns ? Self.turning : 0.001
        let since = { (moment: Double, isWhite: Bool) -> (Bool, Double)? in
            let age = (now - moment) / turning
            return age < 0 ? nil : age >= 1 ? (isWhite, 1) : age < 0.5 ? (!isWhite, 1 - age * 2) : (isWhite, age * 2 - 1)
        }
        return clicks[index].flatMap { since($0, true) } ?? since(showsFrom + Self.shown, false) ?? since(showsFrom, true) ?? (false, 1)
    }

    var shapes: [Shape] {
        guard hasBegun else { return [Self.button("Start")] }
        guard round < rounds else { return [Self.button("Play again")] }
        return (0..<columns * columns).map { index in
            let (isWhite, part) = look(index), box = box(index), height = max(1, Int(Double(box.height) * part))
            return Shape(box: PixelRect(x: box.x, y: box.midY - height / 2, width: box.width, height: height), color: isWhite ? .white : flashes && now < clickedAt + 0.1 ? PixelColor(red: 70, green: 140, blue: 200) : .tile)
        }
    }

    private mutating func begin(at now: Double) {
        (chosen, clicks) = ([], [:])
        while chosen.count < min(round + 3, columns * columns - 2) { chosen.insert(dice.roll(columns * columns)) }
        (left, showsFrom) = (chosen, now + (turns && round == 0 ? 0 : 0.8))
    }

    mutating func tick(at now: Double) { self.now = now }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        guard hasBegun else { hasBegun = true; return begin(at: now) }
        guard let hit = (0..<columns * columns).first(where: { box($0).contains(x: x, y: y) }) else { return }
        guard now > showsFrom + Self.shown else { early += 1; return }
        clickedAt = now
        if left.remove(hit) == nil { wrong += 1 } else { clicks[hit] = now }
        if left.isEmpty { round += 1; begin(at: now + 0.3) }
    }
}
