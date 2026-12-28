import WispVisuals
import XCTest
@testable import WispPlayer

@MainActor
final class ShowTests: PlayerTestCase {
    private func reel(_ answer: String = PlayerTestCase.offered) throws -> Reel { try scene(answer).reel }

    func testStartsOnceTheFinishedPictureHasMadeWay() throws {
        let reel = try reel()
        let show = Show(reel).played(at: 10, along: .end)
        XCTAssertTrue(show.isRunning)
        XCTAssertEqual(show.time(at: 10 + Show.fade), 0, "the first places stay until they are there")
        XCTAssertEqual(show.time(at: 10 + Show.fade + 0.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(show.advanced(to: 10 + Show.fade + reel.length + 0.01, along: .end).phase, .still)
    }

    func testAnotherSpeedNeverMakesItJump() throws {
        let show = Show(try reel()).played(at: 10, along: .end)
        let now = 10 + Show.fade + 0.4
        let slow = show.going(.slow, at: now)
        XCTAssertEqual(slow.time(at: now), show.time(at: now), accuracy: 1e-9)
        XCTAssertEqual(slow.time(at: now + 1), show.time(at: now) + 0.5, accuracy: 1e-9)
        XCTAssertEqual(slow.going(.fast, at: now + 1).time(at: now + 1.2), show.time(at: now) + 0.9, accuracy: 1e-9)
        XCTAssertEqual(slow.untilEnd(at: now), (show.playback.length - 0.4) * 2, accuracy: 1e-9)
    }

    func testHoldingIsNoPause() throws {
        let show = Show(try reel()).played(at: 0, along: .end)
        let held = show.held(at: 1)
        XCTAssertTrue(held.isHeld)
        XCTAssertEqual(held.time(at: 50), held.time(at: 1))
        let on = held.letGo(at: 50, along: .end)
        XCTAssertTrue(on.isRunning)
        XCTAssertFalse(on.isHeld)
        XCTAssertEqual(on.time(at: 50.5), held.time(at: 1) + 0.5, accuracy: 1e-9)
        XCTAssertFalse(show.paused(at: 1).letGo(at: 2, along: .end).isRunning, "a pause stays")
        XCTAssertFalse(show.paused(at: 1).held(at: 2).isHeld)
    }

    func testScrubbingCatchesWhereSomethingBegins() throws {
        let show = Show(try reel()).played(at: 0, along: .end).paused(at: 1)
        let tick = try XCTUnwrap(show.ticks.first)
        XCTAssertEqual(show.ticks.count, 1)
        XCTAssertEqual(show.sought(to: tick + 0.015).part(at: 0), tick, accuracy: 1e-9)
        XCTAssertEqual(show.sought(to: tick + 0.05).part(at: 0), tick + 0.05, accuracy: 1e-9)
        XCTAssertEqual(show.sought(to: 7).part(at: 0), 1)
        XCTAssertTrue(show.sought(to: 1).startsOver)
    }

    func testShowsStillPicturesWhereNothingMayMove() throws {
        let reel = try reel()
        let show = Show(reel, isStill: true).played(at: 0, along: .end)
        XCTAssertFalse(show.needsFrames)
        let ends = reel.keyTimes
        XCTAssertEqual(ends.count, 3)
        let start = Show.fade
        XCTAssertEqual(show.time(at: start + 0.1), ends[0])
        XCTAssertEqual(show.time(at: start + Show.glance - 0.1), ends[0], "nothing between two pictures")
        XCTAssertEqual(show.time(at: start + Show.glance + 0.1), ends[1])
        XCTAssertEqual(try XCTUnwrap(show.untilNextPicture(at: start + 0.6)), Show.glance - 0.6, accuracy: 1e-6)
        XCTAssertEqual(show.captionTime(at: start + Show.glance + 0.1), reel.beats[1].start, "the words say what comes next")
        XCTAssertEqual(show.advanced(to: start + Show.glance * 2 + 0.01, along: .end).phase, .still)
        XCTAssertEqual(show.sought(to: 0.4).part(at: 0), 0.5, accuracy: 1e-9)
    }

    func testAPlayWithWordsWaitsForThem() throws {
        let reel = try reel(Self.spoken)
        let cues = reel.beats.map(\.step.cue)
        let show = Show(reel).begun(at: 0, along: cues[0])
        XCTAssertTrue(show.isRunning)
        let waiting = show.advanced(to: 30, along: cues[0])
        XCTAssertEqual(waiting.phase, .waiting)
        XCTAssertEqual(waiting.time(at: 60), reel.beats[1].start, accuracy: 1e-9)
        XCTAssertTrue(waiting.advanced(to: 60, along: cues[1]).isRunning)
    }
}
