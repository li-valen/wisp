@testable import LiveWatchCore
import LiveWatchFakes
import XCTest

final class ChangeLogTests: XCTestCase {
    private let start = ContinuousClock.now
    private let screen = area(0, 0, 320, 200)
    private let button = area(40, 40, 60, 20)

    private func at(_ seconds: Double) -> ContinuousClock.Instant { start + .seconds(seconds) }

    /// A log that began long before the start.
    private func log(_ changes: [(Double, PixelRect)], since: Double = -30) -> ChangeLog {
        changes.sorted { $0.0 < $1.0 }.reduce(ChangeLog(of: screen, since: at(since))) { $0.adding([$1.1], at: at($1.0)) }
    }

    // MARK: - What changed

    func testOnlyWhatCameAfterTheMomentIsNew() {
        let log = log([(1, area(0, 0, 9, 9)), (2, button), (2.5, area(200, 100, 5, 5))])
        let change = log.change(on: 4, since: at(1), now: at(3))
        XCTAssertEqual(change?.display, 4)
        XCTAssertEqual(change?.areas, [button, area(200, 100, 5, 5)])
        XCTAssertEqual(change?.firstAt, at(2))
        XCTAssertEqual(change?.lastAt, at(2.5))
        XCTAssertNil(log.change(on: 4, since: at(2.5), now: at(3)))
    }

    func testTheSamePlaceIsNamedOnce() {
        let log = log([(1, button), (1.1, button), (1.2, area(50, 45, 10, 5))])
        XCTAssertEqual(log.change(on: 1, since: at(0), now: at(2))?.areas, [button])
    }

    func testManyPlacesBecomeSixteenThatHoldThemAll() {
        let places = (0..<50).map { area($0 % 10 * 32, $0 / 10 * 40, 6, 6) }
        let log = log(places.enumerated().map { (Double($0.offset) / 50, $0.element) })
        let areas = log.change(on: 1, since: at(-1), now: at(2))?.areas ?? []
        XCTAssertEqual(areas.count, WatchLimits.areas)
        for place in places { XCTAssertTrue(areas.contains { $0.contains(place) }, "\(place)") }
        XCTAssertEqual(areas.map(\.area), areas.map(\.area).sorted(by: >), "the largest first")
    }

    func testWhatItCannotKnowIsNewAllOver() {
        let quiet = log([], since: 0)
        XCTAssertEqual(quiet.change(on: 1, since: at(-0.1), now: at(1))?.areas, [screen], "before it began")
        XCTAssertNil(quiet.change(on: 1, since: at(0), now: at(1)))
        XCTAssertNil(quiet.change(on: 1, since: at(1), now: at(11)))
        XCTAssertEqual(quiet.change(on: 1, since: at(0.9), now: at(11))?.areas, [screen], "longer ago than it remembers")
    }

    func testAnotherSizeIsNewAllOverAndForgetsTheOldPlaces() {
        let spinning = stride(from: -4.0, to: 0, by: 0.1).map { ($0, button) }
        let large = area(0, 0, 640, 400)
        let log = log(spinning).restarted(as: large, at: at(1)).adding([button], at: at(1.5))
        XCTAssertEqual(log.change(on: 1, since: at(0), now: at(2))?.areas, [large])
        XCTAssertEqual(log.change(on: 1, since: at(1), now: at(2))?.areas, [button], "a place in the old picture means nothing")
    }

    func testItDoesNotGrowForever() {
        let log = log((0..<6000).map { (Double($0) / 30, button) })
        XCTAssertLessThan(log.count, 750, "about 23 seconds")
    }

    // MARK: - What moves by itself

    func testAreasThatChangedInEachOfTheThreeSecondsBeforeDoNotCount() {
        let spinner = stride(from: -3.2, to: 2, by: 0.1).map { ($0, area(100, 100, 24, 24)) }
        XCTAssertNil(log(spinner).change(on: 1, since: at(0), now: at(2)))
        XCTAssertNil(log(spinner).last(after: at(0)))
        let both = log(spinner + [(1, button)])
        XCTAssertEqual(both.change(on: 1, since: at(0), now: at(2))?.areas, [button])
        XCTAssertEqual(both.first(after: at(0), until: at(2))?.at, at(1))
        XCTAssertEqual(both.last(after: at(0)), at(1))
    }

    func testAQuestionAboutLongAgoStillKnowsWhatMovedByItselfThen() {
        let spinner = stride(from: -13.0, to: 0, by: 0.1).map { ($0, button) }
        XCTAssertNil(log(spinner).change(on: 1, since: at(-9.9), now: at(0)))
    }

    func testASpinnerThatBeganAfterTheStepCounts() {
        let spinner = stride(from: 0.1, to: 6, by: 0.1).map { ($0, area(100, 100, 24, 24)) }
        XCTAssertEqual(log(spinner).change(on: 1, since: at(0), now: at(6))?.areas, [area(100, 100, 24, 24)])
    }

    func testASheetThatJustSlidInCounts() {
        let sheet = stride(from: -0.5, to: 0.3, by: 0.033).map { ($0, area(60, 0, 200, 100)) }
        XCTAssertNotNil(log(sheet).change(on: 1, since: at(0), now: at(1)))
        let pausing = sheet + [(-2.5, area(60, 0, 200, 100))]
        XCTAssertNotNil(log(pausing).change(on: 1, since: at(0), now: at(1)), "nothing moved in the second between")
    }

    func testWithoutThreeSecondsOfWatchingNothingMovesByItself() {
        let spinner = stride(from: -2.8, to: 2, by: 0.1).map { ($0, button) }
        XCTAssertNotNil(log(spinner, since: -2.9).change(on: 1, since: at(0), now: at(2)))
        XCTAssertNil(log(spinner, since: -3).change(on: 1, since: at(0), now: at(2)))
    }

    func testAMenuThatOpensOverAVideoCounts() {
        let video = stride(from: -4.0, to: 1, by: 0.033).map { ($0, area(20, 20, 160, 90)) }
        let menu = area(150, 80, 60, 80)
        XCTAssertEqual(log(video + [(0.5, menu)]).change(on: 1, since: at(0), now: at(1))?.areas, [menu])
    }

    func testMovingPiecesOfAVideoAddUp() {
        let pieces = [area(20, 20, 80, 90), area(100, 20, 80, 90), area(20, 60, 160, 50)]
        let video = stride(from: 0, to: 150, by: 1).map { (Double($0) / 30 - 4, pieces[$0 % 3]) }
        XCTAssertNil(log(video + [(0.5, area(20, 20, 160, 90))]).change(on: 1, since: at(0), now: at(1)))
    }

    /// A person who talks in front of a wall. The compression makes small blocks flicker, each time somewhere else.
    func testACalmVideoHardlyEverCounts() {
        let video = area(80, 60, 640, 360)
        let blocks = (0..<240).flatMap { frame in
            (0..<4).map { block in
                let mixed = (frame * 4 + block) &* 2_654_435_761 >> 7
                return (Double(frame) / 24 - 4, area(video.x + mixed % 79 * 8, video.y + mixed / 79 % 44 * 8, 8, 8))
            }
        }
        let log = log(blocks)
        let steps = stride(from: 0, to: 5, by: 0.05)
        let disturbed = steps.filter { step in log.first(after: at(step), until: at(step + 0.6)) != nil }
        XCTAssertLessThan(disturbed.count, 10, "of 100")
        let menu = area(600, 200, 200, 80)
        XCTAssertEqual(log.adding([menu], at: at(6)).change(on: 1, since: at(3), now: at(7))?.areas.contains(menu), true)
    }

    func testWhatIsWrittenNextToASpinnerCounts() {
        let spinner = stride(from: -4.0, to: 1, by: 0.1).map { ($0, area(100, 100, 16, 16)) }
        let status = area(122, 102, 60, 12)
        XCTAssertEqual(log(spinner + [(0.5, status)]).change(on: 1, since: at(0), now: at(1))?.areas, [status])
    }

    func testThingsFarApartThatMoveByThemselvesDoNotHideWhatIsBetweenThem() {
        let ends = stride(from: -4.0, to: 1, by: 0.1).flatMap { [($0, area(10, 100, 20, 20)), ($0, area(280, 100, 20, 20))] }
        XCTAssertEqual(log(ends + [(0.5, button)]).change(on: 1, since: at(0), now: at(1))?.areas, [button])
        let between = area(140, 104, 8, 12)
        XCTAssertEqual(log(ends + [(0.5, between)]).change(on: 1, since: at(0), now: at(1))?.areas, [between])
    }

    /// An animated banner along the top and a picture down the side touch, and the page lies in the corner between them.
    func testWhatLiesBetweenThingsThatMoveCounts() {
        let (banner, picture) = (area(0, 0, 320, 24), area(0, 60, 40, 140))
        let moving = stride(from: -4.0, to: 1, by: 0.1).flatMap { [($0, banner), ($0 + 0.05, picture)] }
        XCTAssertNil(log(moving).change(on: 1, since: at(0), now: at(1)), "neither of the two counts")
        let panel = area(150, 95, 150, 90)
        let change = log(moving + [(0.5, panel)]).change(on: 1, since: at(0), now: at(1))
        XCTAssertEqual(change?.areas, [panel])
    }

    func testAClockThatTicksOnceASecondDoesNotCountWheneverTheQuestionComes() {
        for phase in stride(from: 0, to: 1, by: 0.01) {
            // A frame comes up to 33 ms late, so ticks are not exactly a second apart.
            let ticks = (0..<12).map { (Double($0) - 6 + phase + Double($0 * 7 % 4) * 0.011, area(280, 5, 7, 11)) }
            XCTAssertNil(log(ticks).change(on: 1, since: at(0), now: at(6)), "\(phase)")
        }
    }

    func testALetterTypedAtABlinkingCursorCounts() {
        let cursor = area(100, 50, 2, 18)
        let blinking = stride(from: -5.0, to: 2, by: 0.53).map { ($0, cursor) }
        XCTAssertNil(log(blinking).change(on: 1, since: at(0), now: at(2)))
        let narrow = area(100, 50, 5, 18)  // an "i", and the cursor behind it
        XCTAssertEqual(log(blinking + [(0.2, narrow)]).change(on: 1, since: at(0), now: at(2))?.areas, [narrow])
    }

    func testTypingForThreeSecondsDoesNotHideTheNextLetter() {
        let letters = (0..<40).map { (Double($0) / 10 - 4, area(10 + $0 * 7, 50, 9, 18)) }
        let next = area(290, 50, 9, 18)
        XCTAssertEqual(log(letters + [(0.2, next)]).change(on: 1, since: at(0), now: at(1))?.areas, [next])
    }

    // MARK: - One place

    func testAPlaceOnlyHearsOfWhatTouchesIt() {
        let log = log([(1, button), (2, area(200, 100, 30, 30))])
        XCTAssertEqual(log.last(after: at(0), in: button), at(1))
        XCTAssertNil(log.first(after: at(0), until: at(3), in: area(0, 150, 30, 30)))
        XCTAssertEqual(log.first(after: at(0), until: at(3), in: area(210, 110, 5, 5))?.at, at(2))
        XCTAssertNil(log.first(after: at(0), until: at(1.5), in: area(210, 110, 5, 5)), "too late")
    }

    // MARK: - With real pictures

    /// The seconds of a clock as the menu bar draws them, over two and a half minutes.
    func testAWrittenClockHardlyEverCounts() throws {
        let diff = PictureDiff()
        let pictures = try (0..<150).map { second in
            let text = String(format: "Sun 27 Dec 14:%02d:%02d", 58 + second / 60 > 59 ? 0 : 58 + second / 60, second % 60)
            return try ChangePictures.text(text, size: 13.7, shade: 0.1, width: 180, height: 30)
        }
        var log = ChangeLog(of: pictures[0].bounds, since: at(0))
        var counted = 0
        for second in 1..<pictures.count {
            log = log.adding(diff.areas(from: pictures[second - 1], to: pictures[second]), at: at(Double(second)))
            guard second > 4 else { continue }
            if log.change(on: 1, since: at(Double(second) - 0.5), now: at(Double(second))) != nil { counted += 1 }
        }
        XCTAssertLessThanOrEqual(counted, 2, "once a minute the minutes change as well")
    }

    /// The worst that can be: sixteen new places in every frame for as long as it remembers.
    func testAnAnswerIsQuickHoweverMuchMoves() {
        let whole = area(0, 0, 1596, 1036)
        let log = (0..<390).reduce(ChangeLog(of: whole, since: at(-20))) { log, frame in
            let places = (0..<16).map { area(($0 * 97 + frame * 31) % 1500, ($0 * 61 + frame * 17) % 950, 40 + frame % 50, 40) }
            return log.adding(places, at: at(Double(frame) / 30 - 3))
        }
        #if DEBUG
            XCTAssertNotNil(log.change(on: 1, since: at(0), now: at(10)))
        #else
            let times = (0..<20).map { _ in
                ContinuousClock().measure { XCTAssertNotNil(log.change(on: 1, since: at(0), now: at(10))) }
            }
            print("the longest answer: \(times.min() ?? .zero)")
            XCTAssertLessThan(times.min() ?? .seconds(1), .milliseconds(10))
        #endif
    }
}

private func area(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> PixelRect {
    PixelRect(x: x, y: y, width: width, height: height)
}
