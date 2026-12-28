import WispCore
import XCTest
@testable import Wisp

/// Marks belong to the window in the picture, wherever the person is when they come, and a glance at another app takes nothing away.
@MainActor
final class MarkGlanceTests: MarkTestCase {
    // MARK: The window in the picture

    /// Asked in Chrome, and Slack is in front when the first mark comes.
    func testMarksStandOnTheWindowInThePicture() {
        begin([chrome, slack])
        _ = drawings.words(in: Self.ring)
        XCTAssertEqual(keeper.windows, [7], "It is looked for from the first moment on, also if it is on another desktop by now")
        drawings.looked(at: [slack, chrome])
        XCTAssertEqual(counts, [1, 0])
        XCTAssertEqual(seen, [], "Not over Slack")
        drawings.looked(at: [chrome, slack])
        XCTAssertEqual(seen, ["Share"])
        _ = drawings.words(in: "@circle 600 400 80 40 \"Then this\"\n")
        XCTAssertEqual(seen, ["Share", "Then this"])
    }

    func testAWindowThatMovedBeforeTheFirstMarkGetsNone() {
        begin([chrome])
        _ = drawings.words(in: Self.ring)
        drawings.looked(at: [chrome.moved(by: 40)])
        XCTAssertEqual(counts, [0, 0])
        _ = drawings.words(in: Self.ring)
        XCTAssertEqual(counts, [0, 0], "The picture is out of date there")
        XCTAssertEqual(note(), "")
    }

    func testWithoutAListTheFirstLookDecidesAsBefore() {
        begin()
        _ = drawings.words(in: Self.ring)
        drawings.looked(at: [chrome, slack])
        XCTAssertEqual(keeper.windows, [7])
        XCTAssertEqual(seen, ["Share"])
    }

    /// The pictures between two turns of a task come without one.
    func testForALaterLookTheWindowsAreReadThen() async throws {
        keeper.desk = { [chrome, slack] in [chrome, slack] }
        begin([slack])
        drawings.lookAnew(at: pictures())
        for _ in 0 ..< 200 where keeper.pictured == nil { try await Task.sleep(for: .milliseconds(5)) }
        _ = drawings.words(in: Self.ring)
        drawings.looked(at: [slack, chrome])
        XCTAssertEqual(keeper.windows, [7])
        XCTAssertEqual(seen, [])
    }

    func testTheWindowsAreReadTogetherWithThePictures() async throws {
        var camera = Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) })
        let without = try await camera.capture()
        XCTAssertEqual(without.compactMap(\.desk).count, 0, "A stand-in never looks at this Mac")
        camera.windows = { [chrome] in XCTAssertFalse(Thread.isMainThread); return [chrome] }
        let screens = try await camera.capture()
        XCTAssertEqual(screens.map(\.desk), [[chrome], [chrome]])
        XCTAssertEqual(screens[0].withOneSharpPicture.desk, [chrome])
        let picture = SyntheticScreen.blank(TwoDisplays.laptopPicture)
        let shot = Shot(displayFrame: TwoDisplays.laptop.frame, hidesWisp: true, take: { picture }, takeSharp: { _ in picture })
        camera = Camera(find: { [shot] }, displayFrames: { [TwoDisplays.laptop.frame] }, pointer: { CGPoint(x: 700, y: 500) }, windows: { [chrome] in [chrome] })
        let sharp = await (try await camera.capture()).sharpened(upTo: 2000)
        XCTAssertEqual(sharp.map(\.desk), [[chrome]], "Also with the sharper picture of a proof")
        XCTAssertNil(sharp[0].withoutPicture.desk, "Nothing holds on to it")
    }

    // MARK: A glance

    func testAGlanceTakesNothingAway() {
        begin([chrome, slack])
        _ = drawings.words(in: "@step 1 400 300 \"One\"\n@step 2 500 300 \"Two\"\n")
        drawings.looked(at: [chrome, slack])
        drawings.looked(at: [slack, chrome])
        XCTAssertEqual(seen, [])
        _ = drawings.words(in: "@step 3 600 300 \"Three\"\n")
        XCTAssertEqual(seen, [], "What comes meanwhile waits with the others")
        drawings.looked(at: [slack, chrome])
        XCTAssertEqual(seen, [])
        drawings.looked(at: [chrome, slack])
        _ = drawings.words(in: "@step 4 700 300 \"Four\"\n")
        XCTAssertEqual(seen, ["One", "Two", "Three", "Four"])
        XCTAssertTrue(note().contains("\"Four\""))
    }

    func testMarksThatCannotBeSeenStillEndWithTheirTime() async throws {
        answer(Self.ring, on: [chrome, slack])
        drawings.looked(at: [slack, chrome])
        drawings.voiceEnded()
        for _ in 0 ..< 200 where clock.sleeping == 0 { try await Task.sleep(for: .milliseconds(5)) }
        clock.advance(by: .seconds(20))
        for _ in 0 ..< 200 where counts != [0, 0] { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(counts, [0, 0])
        XCTAssertEqual(keeper.windows, [7], "until the next look")
        drawings.looked(at: [chrome, slack])
        XCTAssertEqual(keeper.hidden, [])
    }

    func testThatIsNothingWhichCannotBeSeen() {
        answer(Self.ring, on: [chrome, slack])
        drawings.looked(at: [slack, chrome])
        XCTAssertFalse(drawings.hasAnyMarks)
        XCTAssertFalse(drawings.keepMarks())
        drawings.looked(at: [chrome, slack])
        XCTAssertTrue(drawings.keepMarks())
    }

    /// With full-screen windows every change of the app is one of the desktop, too.
    func testAnotherDesktopIsAGlanceAsWell() {
        answer(Self.ring, on: [chrome, slack])
        drawings.desktopChanged()
        drawings.looked(at: [slack, chrome.away()])
        XCTAssertEqual(counts, [1, 0])
        XCTAssertEqual(seen, [])
        drawings.desktopChanged()
        drawings.looked(at: [chrome])
        XCTAssertEqual(seen, ["Share"])
        answer("@circle 400 10 80 10 \"The clock\"\n", on: [chrome])
        drawings.desktopChanged()
        XCTAssertEqual(counts, [0, 0], "Nobody can say what is under the menu bar's place by then")
    }

    // MARK: Two windows

    func testOnlyTheMarksOfTheWindowThatMovedGo() {
        let left = DeskWindow(number: 1, process: 1, frame: CGRect(x: 0, y: 70, width: 700, height: 870))
        let right = DeskWindow(number: 2, process: 2, frame: CGRect(x: 700, y: 70, width: 800, height: 870))
        begin([left, right])
        _ = drawings.words(in: "@circle 100 300 80 40 \"Left\"\n@circle 1000 300 80 40 \"Right\"\n")
        let area = drawings.screens[0].markedAreas[1]
        drawings.looked(at: [left.moved(by: 30), right])
        XCTAssertEqual(seen, ["Right"])
        XCTAssertEqual(drawings.screens[0].markedAreas, [area])
        XCTAssertTrue(note().contains("\"Right\"") && !note().contains("\"Left\""), note())
        _ = drawings.words(in: "@circle 100 500 80 40 \"Left again\"\n@circle 1000 500 80 40 \"Right again\"\n")
        XCTAssertEqual(seen, ["Right", "Right again"])
        XCTAssertTrue(drawings.keepMarks())
        drawings.looked(at: [right])
        XCTAssertEqual(keptLabels, [["Right", "Right again"]])
        drawings.looked(at: [left])
        XCTAssertEqual(keptLabels, [])
    }
}
