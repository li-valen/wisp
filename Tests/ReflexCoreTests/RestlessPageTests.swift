import LiveWatchCore
import XCTest
@testable import ReflexCore

/// What pages do around a game, whichever it is: they take their time after a click, put something else beside it, and end.
final class RestlessPageTests: XCTestCase {
    /// The page behind "Start" is loaded first. Until then the old one stands there.
    func testAPageMayTakeItsTimeAfterStart() {
        for seconds in [0.35, 0.8, 1.8] {
            let numbers = GameWorld(Restless(OrderGame(from: 4, to: 9), startsAfter: seconds))
            XCTAssertEqual(numbers.run("order()"), .quiet, "\(seconds)")
            XCTAssertEqual(numbers.game.game.rounds, 6, "\(seconds)")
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
        guard let adAfter, let begunAt, case let age = now - begunAt - adAfter, age >= 0 else { return game.shapes }
        if blinks { return game.shapes + (Int(age / 0.4) % 2 == 0 ? [Shape(box: ad, color: .leaf)] : []) }
        let first = Shape(box: PixelRect(x: ad.x, y: ad.y, width: ad.width, height: 24), color: .sky)
        guard age >= 0.08 else { return game.shapes + [first] }
        return game.shapes + [Shape(box: ad, color: .sky), Shape(box: PixelRect(x: 620, y: 140, width: 60, height: 90), color: .black), Shape(box: PixelRect(x: 700, y: 300, width: 70, height: 30), color: .scarlet, text: "Play")]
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
