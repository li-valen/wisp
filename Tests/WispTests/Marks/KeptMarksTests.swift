import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Marks that sit on their button, that stay because the person said so, and that go when their window moves. No window is opened, and the
/// windows of this Mac are never looked at.
@MainActor
final class KeptMarksTests: XCTestCase {
    private let clock = ManualClock()
    private var displays = TwoDisplays.all
    private var time = ContinuousClock.now
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { [unowned self] in displays }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.clock = clock
        drawings.frontApp = { 100 }
        drawings.keeper.now = { [unowned self] in time }
        return drawings
    }()
    private var keeper: MarkKeeper { drawings.keeper }
    private var counts: [Int] { drawings.screens.map(\.marks.count) }

    private static let ring = "@circle 400 300 80 40 \"Save\"\nHere it is."

    private func answer(_ text: String, on pictures: [CapturedScreen]? = nil) {
        _ = drawings.begin(question: "Where?", on: pictures ?? TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: text)
        _ = drawings.finish()
    }

    /// A window under the first screen's marks, and one of another app that is as large as the display.
    private func editor(movedBy dx: CGFloat = 0, isOnScreen: Bool = true) -> DeskWindow {
        DeskWindow(number: 7, process: 100, frame: CGRect(x: 200 + dx, y: 200, width: 900, height: 700), isOnScreen: isOnScreen)
    }
    private let browser = DeskWindow(number: 8, process: 200, frame: TwoDisplays.laptop.frame)

    // MARK: Sitting on a button

    /// 100 points from the left and top of the laptop.
    private let button = CGRect(x: 100, y: TwoDisplays.laptop.frame.maxY - 128, width: 84, height: 28)
    private let scale = CGFloat(TwoDisplays.laptopPicture.width) / TwoDisplays.laptop.frame.width

    private func pixels(_ rect: CGRect) -> String {
        [rect.minX, rect.minY, rect.width, rect.height].map { "\(Int(($0 * scale).rounded()))" }.joined(separator: " ")
    }

    func testRingsAndFramesSitExactlyOnTheirButton() throws {
        keeper.fit = { [button] in MarkFit(controls: [button], window: TwoDisplays.laptop.frame) }
        let guess = pixels(CGRect(x: 112, y: 106, width: 80, height: 30))
        answer("@circle \(guess) \"Share\"\n@box \(guess)\n@step 1 \(pixels(CGRect(x: 130, y: 108, width: 0, height: 0)).split(separator: " ").prefix(2).joined(separator: " "))\nHere.")
        let screen = drawings.screens[0]
        XCTAssertEqual(screen.marks.count, 3)
        for area in screen.markedAreas.prefix(2) {
            let place = area.insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom)
            for (side, own) in [(place.minX, button.minX), (place.minY, button.minY), (place.width, button.width), (place.height, button.height)] {
                XCTAssertEqual(side, own, accuracy: 0.5)
            }
        }
        XCTAssertEqual(screen.middles[2].y, button.midY, accuracy: 0.5)
        guard case let .circle(_, label, number) = screen.marks[0] else { return XCTFail("no ring") }
        XCTAssertEqual([label, "\(number)"], ["Share", "1"])
    }

    func testFarOffOrWithoutAListNothingMoves() {
        let line = "@circle 600 500 80 40 \"Save\"\n@underline 100 120 50\n@pen 100 100 150 130\n@marker 100 100 80 28\n@arrow 100 100 150 130\nHere."
        answer(line)
        let before = drawings.screens[0].marks
        keeper.fit = { [button] in MarkFit(controls: [button], window: nil) }
        answer(line)
        XCTAssertEqual(before.count, 5)
        XCTAssertEqual(drawings.screens[0].marks, before)
    }

    func testAMarkNeverMovesWhenTheListChanges() {
        answer("@circle 110 110 80 30 \"Share\"\nHere.")
        let before = drawings.screens[0]
        keeper.fit = { [button] in MarkFit(controls: [button], window: nil) }
        _ = drawings.words(in: "And that is all.\n")
        XCTAssertEqual(drawings.screens[0], before)
    }

    // MARK: Staying

    func testKeptMarksStayWhateverComesNext() async throws {
        answer(Self.ring)
        let shown = drawings.screens[0]
        drawings.voiceEnded()
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(keeper.kept.map(\.screen), [shown], "To the last pixel")
        clock.advance(by: .seconds(400))
        answer("@clear\n@circle 700 300 80 40 \"Open\"\nAnd here.")
        drawings.stop()
        drawings.forget()
        XCTAssertEqual(keeper.kept.map(\.screen), [shown], "Like a pinned board")
        XCTAssertEqual(counts, [])
        drawings.wipeMarks()
        XCTAssertEqual(keeper.kept, [])
        XCTAssertFalse(drawings.keepMarks(), "There is nothing to keep")
    }

    func testMarksOfTwoAnswersAreKeptSideBySide() throws {
        answer(Self.ring)
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertTrue(drawings.keepMarks(), "Saying it twice is no question")
        answer("@underline 400 380 80 \"Below\"\nHere.")
        let (kept, new) = (keeper.kept[0].screen, drawings.screens[0])
        XCTAssertEqual(new.taken, kept.room)
        let label = try XCTUnwrap(new.room.last)
        for old in kept.room { XCTAssertFalse(label.intersects(old), "\(label) \(old)") }
        let layers = MarkWindows.layers(drawings.screens, kept: keeper.kept)
        XCTAssertEqual(layers.map(\.screen), [kept, new])
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(keeper.kept.map(\.screen), [kept, new])
        XCTAssertEqual(MarkWindows.layers([kept, new], kept: keeper.kept).count, 2, "Never twice, not even for a moment")
    }

    func testABoardKeepsClearOfKeptMarks() throws {
        answer("@circle 100 100 900 600 \"Here\"\nHere.")
        XCTAssertTrue(drawings.keepMarks())
        answer("@board flow \"Steps\"\n@node a \"One\"\n@node b \"Two\"\nThere.")
        let board = try XCTUnwrap(drawings.boards.first)
        XCTAssertFalse(keeper.kept[0].screen.markedAreas.contains { $0.intersects(board.frame) })
    }

    // MARK: What moves under them

    func testMarksGoWhenTheirWindowMovesOrCloses() {
        for change in [[editor(movedBy: 30), browser], [browser]] {
            answer(Self.ring + "\n@circle 10 20 30 40 s2\n")
            drawings.looked(at: [editor(), browser])
            drawings.looked(at: [editor(), browser])
            XCTAssertEqual(counts, [1, 1])
            drawings.looked(at: change)
            XCTAssertEqual(counts, [0, 1], "Only on that screen: \(change)")
            let note = keeper.note(on: TwoDisplays.pictures()) ?? ""
            XCTAssertTrue(note.contains("s2") && !note.contains("Save"), "Its place is out of date: \(note)")
        }
    }

    /// The picture that the answer talks about is from before the window moved.
    func testNothingMoreIsMarkedWhereAWindowMovedAway() {
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: Self.ring + "\n")
        drawings.looked(at: [editor()])
        drawings.looked(at: [editor(movedBy: 200)])
        _ = drawings.words(in: "@circle 600 400 80 40 \"Then this\"\n@circle 10 20 30 40 \"And that\"\n")
        XCTAssertEqual(counts, [1, 0], "The second one is beside the window")
        answer(Self.ring)
        XCTAssertEqual(counts, [1, 0], "The next question has new pictures")
    }

    func testKeptMarksComeBackWithTheirWindow() {
        answer(Self.ring)
        XCTAssertTrue(drawings.keepMarks())
        drawings.looked(at: [editor()])
        XCTAssertTrue(keeper.isShowing)
        for away in [[browser, editor()], [browser, editor(isOnScreen: false)]] {
            drawings.looked(at: away)
            XCTAssertEqual(keeper.kept.count, 1)
            XCTAssertFalse(keeper.isShowing, "Escape belongs to the app in front")
            XCTAssertFalse(drawings.keepMarks())
            XCTAssertEqual(MarkWindows.layers([], kept: keeper.kept).map(\.isInSight), [false])
            XCTAssertNil(keeper.note(on: TwoDisplays.pictures()))
            drawings.looked(at: [editor(), browser])
            XCTAssertTrue(keeper.isShowing)
        }
        drawings.looked(at: [editor(movedBy: 5)])
        XCTAssertEqual(keeper.kept, [])
    }

    func testAWindowThatNeverComesBackIsForgotten() {
        answer(Self.ring)
        XCTAssertTrue(drawings.keepMarks())
        drawings.looked(at: [editor()])
        drawings.looked(at: [editor(isOnScreen: false)])
        time += MarkKeeper.patience
        drawings.looked(at: [editor(isOnScreen: false)])
        XCTAssertEqual(keeper.kept.count, 1)
        time += .seconds(2)
        drawings.looked(at: [editor(isOnScreen: false)])
        XCTAssertEqual(keeper.kept, [])
        XCTAssertEqual(keeper.windows, [7], "until the next look")
        drawings.looked(at: [])
        XCTAssertEqual(keeper.windows, [])
    }

    func testScrollingCountsOnlyInTheirWindow() {
        answer(Self.ring)
        XCTAssertTrue(drawings.keepMarks())
        drawings.looked(at: [editor(), browser])
        drawings.scrolled(at: CGPoint(x: 50, y: 50))
        XCTAssertEqual(keeper.kept.count, 1, "in the browser behind it")
        drawings.scrolled(at: CGPoint(x: 700, y: 500))
        XCTAssertEqual(keeper.kept, [])
    }

    func testADisplayThatIsGoneTakesThemAlong() {
        answer(Self.ring + "\n@circle 10 20 30 40 s2\n")
        XCTAssertTrue(drawings.keepMarks())
        displays = [TwoDisplays.laptop]
        drawings.displaysChanged()
        XCTAssertEqual(keeper.kept.map(\.screen.id), [1])
    }

    // MARK: What Claude is told

    func testWhatWasMarkedIsToldInTheNewPictures() throws {
        answer("@circle 400 300 80 40 \"The \\\"Save\\\" button\"\n@pen 10 20 30 40 50 60 s2\nHere.")
        drawings.removeMarks()
        let screens = TwoDisplays.pictures(pointerOnMonitor: true)
        let sharp = CapturedScreen(
            image: ScreenImage(jpeg: Data(), label: "", size: PixelSize(width: 3200, height: 2078)), displayFrame: TwoDisplays.laptop.frame, hasCursor: false
        )
        let note = try XCTUnwrap(keeper.note(on: [screens[0], sharp]))
        XCTAssertTrue(note.contains("@circle 800 600 160 80 \"The \\\"Save\\\" button\" s2\n@pen 10 20 30 40 50 60\n"), note)
        var splitter = AnswerSplitter()
        let read = (splitter.feed(note) + splitter.finish()).filter { if case .draw = $0 { true } else { false } }
        XCTAssertEqual(read.count, 2, "Each line can be read")
        XCTAssertNil(keeper.note(on: []), "Its display is gone")
    }

    func testItIsToldForAMinute() {
        answer(Self.ring)
        time += .seconds(500)
        XCTAssertNotNil(keeper.note(on: TwoDisplays.pictures()), "They are still up")
        drawings.removeMarks()
        time += .seconds(59)
        XCTAssertNotNil(keeper.note(on: TwoDisplays.pictures()))
        time += .seconds(2)
        XCTAssertNil(keeper.note(on: TwoDisplays.pictures()))
    }

    /// Marks can leave the screen without `removeMarks`, and must not count as up for ever.
    func testAMinuteCountsHoweverTheyWent() {
        for leave in [
            { self.drawings.displaysChanged() }, { _ = self.drawings.begin(question: "And now?", on: TwoDisplays.pictures(), isDrawing: true) }, { self.drawings.desktopChanged() },
        ] as [() -> Void] {
            displays = TwoDisplays.all
            answer(Self.ring)
            displays = [TwoDisplays.monitor]
            leave()
            time += .seconds(61)
            XCTAssertNil(keeper.note(on: TwoDisplays.pictures()))
        }
    }

    func testWhatIsWipedAfterAnHourIsStillToldForAMinute() throws {
        answer(Self.ring)
        XCTAssertTrue(drawings.keepMarks())
        time += .seconds(3600)
        drawings.wipeMarks()
        time += .seconds(30)
        XCTAssertTrue(try XCTUnwrap(keeper.note(on: TwoDisplays.pictures())).contains("wiped"))
    }

    func testOnlyWhatWasThereIsCalledWiped() {
        answer(Self.ring)
        XCTAssertTrue(drawings.keepMarks())
        answer("@underline 400 380 80 \"Below\"\nHere.")
        drawings.removeMarks()
        time += .seconds(120)
        drawings.wipeMarks()
        XCTAssertNil(keeper.note(on: TwoDisplays.pictures()), "The newer marks went by themselves, long ago")
    }

    /// Claude wipes its own marks in the middle of an answer and goes on. The new ones stand on their own window.
    func testMarksAfterAClearStandOnTheirOwnWindow() {
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@circle 10 1000 30 20 \"Low\"\n")
        drawings.looked(at: [editor(), browser])
        _ = drawings.words(in: "@clear\n" + Self.ring + "\n")
        drawings.looked(at: [editor(), browser])
        XCTAssertEqual(keeper.windows, [7])
        drawings.looked(at: [editor(movedBy: 40), browser])
        XCTAssertEqual(counts, [0, 0])
    }

    func testClaudeHearsWhatWasKeptAndWhatWasWiped() throws {
        answer(Self.ring)
        XCTAssertTrue(drawings.keepMarks())
        let kept = try XCTUnwrap(keeper.note(on: TwoDisplays.pictures()))
        XCTAssertTrue(kept.hasPrefix("The person keeps"), kept)
        XCTAssertEqual(kept.components(separatedBy: "@circle").count, 2, "and it is not told twice")
        answer("@underline 400 380 80 \"Below\"\nHere.")
        XCTAssertTrue(try XCTUnwrap(keeper.note(on: TwoDisplays.pictures())).contains("What you marked last."))
        drawings.wipeMarks()
        let wiped = try XCTUnwrap(keeper.note(on: TwoDisplays.pictures()))
        XCTAssertTrue(wiped.contains("wiped") && wiped.contains("@underline") && !wiped.contains("@circle"), wiped)
        drawings.forget()
        XCTAssertNil(keeper.note(on: TwoDisplays.pictures()))
    }

    /// The check has a memory of its own, and "how do I fix it?" in another app is not about the gap.
    func testMarksOfAProofCheckAreNotToldButCanBeKept() throws {
        _ = drawings.begin(question: "Check my proof", on: TwoDisplays.pictures(), isDrawing: true, marksStay: true)
        _ = drawings.words(in: "@underline 400 300 200 \"gap\"\nZero is left out.") + drawings.finish()
        XCTAssertNil(keeper.note(on: TwoDisplays.pictures()))
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertFalse(drawings.hasLastingMarks)
        XCTAssertTrue(try XCTUnwrap(keeper.note(on: TwoDisplays.pictures())).contains("@underline 400 300 200 \"gap\""))
    }

    func testAStepOrARefusedAnswerEndsIt() {
        answer(Self.ring)
        drawings.screenChanges()
        XCTAssertNil(keeper.note(on: TwoDisplays.pictures()))
        answer(Self.ring)
        drawings.withdraw()
        XCTAssertNil(keeper.note(on: TwoDisplays.pictures()))
    }
}
