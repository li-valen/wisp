import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// The ring of a guide: how long it stays, and what takes it away. No window is opened.
@MainActor
final class GuideMarkTests: MarkTestCase {
    private var guide: Drawings.GuideMark? { drawings.guideMark }
    private var others: [DeskWindow] { [chrome, slack] }

    private func showsStep(_ marks: String? = nil) {
        begin([chrome, slack])
        _ = drawings.words(in: marks ?? Self.ring)
        drawings.answer.isStep = true
        _ = drawings.words(in: "Open the menu.\n") + drawings.finish()
        drawings.looked(at: [chrome, slack])
    }

    func testItStaysAfterTheVoiceAndThroughTheNextQuestion() async throws {
        showsStep()
        let ring = try XCTUnwrap(guide)
        XCTAssertEqual(ring.label, "Share")
        XCTAssertEqual(ring.place.midX, 440 * 1512 / 1600, accuracy: 1)
        let layer = drawings.screens[0].layer
        drawings.voiceEnded()
        XCTAssertEqual(keeper.kept.map(\.screen.layer), [layer], "It is not drawn anew")
        XCTAssertFalse(drawings.screens.hasMarks)
        clock.advance(by: .seconds(1000))
        answer("", on: [chrome, slack])
        XCTAssertEqual(guide, ring)
    }

    func testAnAnswerThatWasStoppedLeavesItsRing() {
        showsStep()
        drawings.stop(keepsMarks: true)
        drawings.wordsAreKnown()
        XCTAssertEqual(guide?.label, "Share")
    }

    func testAStepHasOneRing() {
        showsStep(Self.ring + "@box 900 300 80 40 \"Export\"\n")
        XCTAssertEqual(guide?.label, "Share")
        drawings.voiceEnded()
        XCTAssertEqual(seen, ["Share"])
    }

    /// Whoever is guided needs Escape for menus, and has kept nothing.
    func testItIsNoMarkThatSomebodyHasKept() {
        showsStep()
        drawings.voiceEnded()
        XCTAssertFalse(keeper.isShowing || drawings.hasAnyMarks || drawings.mayMeanMarks("clear that"))
        XCTAssertEqual(note(), "")
        drawings.wipeNewest()
        drawings.wipeMarks()
        XCTAssertNotNil(guide)
        answer(Self.ring, on: others)
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(keeper.newest.count, 1)
        drawings.wipeMarks()
        XCTAssertEqual(keeper.kept.map(\.isGuides), [true])
    }

    func testItMakesRoomForTheMarksOfAnAnswerInBetween() {
        showsStep()
        drawings.voiceEnded()
        XCTAssertEqual(seen, ["Share"])
        answer("@circle 900 300 80 40 \"Print\"\n", on: others)
        XCTAssertEqual(seen, ["Print"])
        drawings.removeMarks()
        XCTAssertEqual(seen, ["Share"], "And is there again after it")
    }

    func testItGoesOutOfSightWithItsWindow() {
        showsStep()
        drawings.voiceEnded()
        drawings.looked(at: [slack, chrome])
        XCTAssertEqual(seen, [])
        XCTAssertNotNil(guide)
        drawings.looked(at: [chrome.called("Untitled, edited"), slack])
        XCTAssertEqual(seen, ["Share"], "Another title only says that they have done something")
    }

    func testAScrollTakesItAwayButItsWindowIsStillLookedFor() {
        showsStep()
        drawings.voiceEnded()
        drawings.scrolled(at: CGPoint(x: 700, y: 500))
        XCTAssertNil(guide)
        XCTAssertEqual(keeper.windows, [chrome.number])
    }

    func testItIsDrawnAnewWhereTheThingIsNow() throws {
        showsStep()
        drawings.voiceEnded()
        let old = try XCTUnwrap(guide)
        drawings.looked(at: [chrome.moved(by: 60), slack])
        XCTAssertNil(guide)
        let place = old.place.offsetBy(dx: 60, dy: 0)
        drawings.drawGuideMark(.init(place: place, label: old.label, display: old.display))
        XCTAssertEqual(try XCTUnwrap(guide).place.midX, place.midX, accuracy: 0.5)
        drawings.looked(at: [chrome.moved(by: 60), slack])
        XCTAssertEqual(seen, ["Share"], "It stands on the window where that is now")
        drawings.looked(at: [chrome.moved(by: 90), slack])
        XCTAssertNil(guide)
    }

    func testATickStandsBesideWhatWasDone() throws {
        showsStep()
        let ring = try XCTUnwrap(guide)
        drawings.dropGuideMark(isDone: true)
        XCTAssertNil(guide)
        XCTAssertFalse(drawings.screens.hasMarks)
        let tick = try XCTUnwrap(drawings.tick)
        XCTAssertFalse(tick.frame.intersects(ring.place))
        XCTAssertTrue(ring.display.contains(tick.frame))
        let edge = GuideTick(beside: .init(place: CGRect(x: 1490, y: 960, width: 20, height: 20), label: "", display: TwoDisplays.laptop.frame))
        XCTAssertTrue(TwoDisplays.laptop.frame.contains(edge.frame))
        drawings.dropGuideMark(isDone: true)
        XCTAssertEqual(drawings.tick, tick, "There was nothing to do any more")
    }
}
