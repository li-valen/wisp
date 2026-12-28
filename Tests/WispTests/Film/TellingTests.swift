import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Marks that come and go with a made-up voice and a made-up clock.
@MainActor
final class TellingTests: XCTestCase {
    private static let ring = "@circle 100 100 90 30 \"First\"\n", box = "@box 400 300 300 200 \"Second\"\n", arrow = "@arrow 200 600 500 700 \"Third\"\n"
    /// 12, 13 and 14 letters.
    private static let words = ["Here is the one.\n", "And here is that.\n", "Then this is it.\n"]

    private var time = 0.0, voice = 0
    private var flown: [PenJob] = [], pointed: [PointTarget] = [], hurried = 0
    private let clock = ManualClock()
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.clock = clock
        drawings.now = { [unowned self] in Date(timeIntervalSinceReferenceDate: time) }
        drawings.voice = { [unowned self] in voice }
        return drawings
    }()

    private func begin(marksStay: Bool = false) {
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true, marksStay: marksStay)
        drawings.onDraw = { [unowned self] in flown += [$0]; return 0.3 }
        drawings.onPoint = { [unowned self] in pointed += [$0] }
        drawings.onHurry = { [unowned self] _ in hurried += 1 }
    }

    private func answer(_ lines: String...) {
        for line in lines { _ = drawings.words(in: line) }
        _ = drawings.finish()
    }

    private func pass(_ seconds: Double, voice: Int? = nil) {
        if let voice { self.voice = voice }
        for _ in 0 ..< Int((seconds / 0.04).rounded(.up)) {
            time += 0.04
            drawings.tellNext()
        }
    }

    private var seen: [String] { drawings.screens.flatMap { screen in screen.seen.sorted().compactMap { screen.marks[$0].shown?.0 } } }
    private var labels: [String] {
        drawings.screens.flatMap { screen in screen.seen.sorted().filter { screen.cues.isEmpty || screen.cues[$0].hasLabel }.compactMap { screen.marks[$0].shown?.0 } }
    }

    func testEachMakesRoomForTheNextOne() {
        begin()
        answer(Self.words[0], Self.ring, Self.words[1], Self.box, Self.words[2])
        XCTAssertEqual(seen, [])
        XCTAssertEqual(flown.count, 0, "Claude wrote it long before the voice is there")
        pass(1, voice: 11)
        XCTAssertEqual(seen, [])
        pass(1, voice: 12)
        XCTAssertEqual([seen, labels], [["First"], ["First"]])
        pass(1, voice: 24)
        XCTAssertEqual(seen, ["First"])
        pass(0.08, voice: 25)
        XCTAssertEqual([seen, labels], [["Second"], ["Second"]])
        XCTAssertEqual(flown.count, 2)
    }

    func testTheStrokeBeginsWhenTheCompanionIsThere() throws {
        begin()
        answer(Self.ring, Self.words[0])
        let cue = try XCTUnwrap(drawings.screens.first?.cues.first), pen = try XCTUnwrap(cue.pen)
        XCTAssertEqual(pen.start.timeIntervalSinceReferenceDate, time + 0.3, accuracy: 0.001)
        XCTAssertEqual(pen.length, flown[0].pen.length, accuracy: 0.001)
        // It is where the ring is, on the desktop.
        let ring = try XCTUnwrap(drawings.screens[0].area(of: drawings.screens[0].marks[0]))
        for part in stride(from: 0.0, through: 1, by: 0.1) { XCTAssertTrue(ring.contains(flown[0].pen.nib(at: part))) }
        XCTAssertTrue(drawings.screens[0].displayFrame.contains(flown[0].rest))
    }

    /// Lines and arrows build a picture. Only their labels take turns.
    func testWhatBuildsAPictureStays() {
        begin()
        answer(Self.arrow, Self.words[0], "@step 1 300 300 \"Fourth\"\n", Self.words[1], Self.box, Self.words[2])
        pass(1, voice: 0)
        pass(1.5, voice: 12)
        XCTAssertEqual([seen, labels], [["Third", "Fourth"], ["Fourth"]])
        pass(1.5, voice: 25)
        XCTAssertEqual([seen, labels], [["Third", "Fourth", "Second"], ["Second"]])
    }

    func testTwoForTheSameWordsStandTogetherWithOneLabel() {
        begin()
        answer(Self.ring, Self.box, Self.words[0])
        pass(0.5, voice: 0)
        XCTAssertEqual(seen, ["First"])
        pass(2)
        XCTAssertEqual([seen, labels], [["First", "Second"], ["Second"]])
    }

    func testAPointMakesRoomToo() {
        begin()
        answer(Self.ring, Self.words[0], "@point 50 50 \"There\"\n", Self.words[1])
        pass(1, voice: 11)
        XCTAssertEqual([seen, pointed.map(\.label)], [["First"], []])
        pass(0.1, voice: 12)
        XCTAssertEqual([seen, pointed.map(\.label)], [[], ["There"]])
    }

    func testAVeryShortSentenceOnlyHurriesThePen() {
        begin()
        answer(Self.ring, "So.\n", Self.box, Self.words[0], Self.arrow, Self.words[1])
        pass(0.2, voice: 1)
        pass(0.4, voice: 2)
        XCTAssertEqual(hurried, 1)
        XCTAssertEqual(flown.count, 2, "The first one was drawn, and the second one is on its way")
        XCTAssertEqual(seen, ["Second"])
    }

    func testWhatIsStoppedNeverCame() {
        begin()
        answer(Self.ring, Self.words[0], Self.box, Self.words[1])
        pass(1, voice: 4)
        drawings.stop(keepsMarks: true)
        pass(3, voice: 0)
        XCTAssertEqual(seen, ["First"])
        XCTAssertEqual(drawings.screens[0].shown.count, 1)
        XCTAssertFalse(drawings.keeper.note(on: TwoDisplays.pictures())?.contains("Second") ?? true, "Claude does not hear of it either")
    }

    func testAKeptMarkStaysWithItsLabelWhileOthersComeAndGo() {
        begin()
        answer(Self.ring, Self.words[0], Self.box, Self.words[1])
        pass(1, voice: 0)
        pass(2, voice: 13)
        XCTAssertEqual(seen, ["Second"])
        XCTAssertTrue(drawings.keepMarks())
        let kept = drawings.keeper.kept[0].screen
        XCTAssertEqual(kept.seen.compactMap { kept.marks[$0].shown?.0 }, ["Second"])
        XCTAssertTrue(kept.cues[1].hasLabel)
        begin()
        voice = 0
        answer(Self.arrow, Self.words[0], Self.ring, Self.words[1])
        pass(1, voice: 0)
        pass(2, voice: 13)
        XCTAssertEqual(drawings.keeper.kept.map(\.screen), [kept], "Nothing of it changes")
        XCTAssertEqual(seen, ["Third", "First"])
    }

    /// "You marked the wrong one" can be about any of them.
    func testClaudeHearsOfThoseThatMadeRoom() throws {
        begin()
        answer(Self.ring, Self.words[0], Self.box, Self.words[1])
        pass(1, voice: 0)
        pass(2, voice: 13)
        let note = try XCTUnwrap(drawings.keeper.note(on: TwoDisplays.pictures()))
        XCTAssertTrue(note.contains("First") && note.contains("Second"), note)
        XCTAssertFalse(drawings.eraseMark(namedIn: "Clear the First ring"), "It cannot be seen")
        XCTAssertTrue(drawings.eraseMark(namedIn: "Clear the Second frame"))
    }

    /// The gaps in a proof stay while the person thinks about them.
    func testTheMarksOfACheckAllStay() {
        begin(marksStay: true)
        answer(Self.ring, Self.words[0], Self.box, Self.words[1])
        pass(1, voice: 0)
        pass(2, voice: 13)
        XCTAssertEqual([seen, labels], [["First", "Second"], ["First", "Second"]])
    }

    func testTheVoiceFailsAndAllMarksStillCome() async throws {
        begin()
        answer(Self.ring, Self.words[0], Self.box, Self.words[1])
        pass(0.5, voice: 0)
        drawings.tellTheRest()
        pass(3)
        XCTAssertEqual(flown.count, 2)
        XCTAssertEqual(seen, ["Second"])
        try await drawings.lastMarks()
    }

    /// Another window is in front. The mark waits for its own, and the companion has no business there.
    func testTheCompanionDoesNotFlyOverAnotherApp() {
        begin()
        let page = DeskWindow(number: 7, process: 100, frame: TwoDisplays.laptop.frame), other = DeskWindow(number: 8, process: 200, frame: TwoDisplays.laptop.frame)
        drawings.looked(at: [page])
        var isHome = false
        drawings.onCovered = { isHome = true }
        answer(Self.ring, Self.words[0], Self.box, Self.words[1])
        pass(1, voice: 0)
        drawings.looked(at: [page])
        drawings.looked(at: [other, page])
        XCTAssertTrue(isHome)
        pass(1, voice: 13)
        XCTAssertEqual(flown.count, 1)
        XCTAssertEqual(seen, ["Second"], "It is there when the person is back")
    }

    // MARK: - Taken away in the middle

    /// Something is kept or cleared beside a task, and the answer goes on.
    func testWhatWaitsComesAfterTheOthersWereKeptOrCleared() throws {
        for isKept in [true, false] {
            (time, voice, flown) = (time + 100, 0, [])
            begin()
            answer(Self.ring, Self.words[0], Self.box, Self.words[1])
            var homes = 0
            drawings.onCovered = { homes += 1 }
            pass(1, voice: 0)
            XCTAssertEqual(seen, ["First"])
            if isKept { XCTAssertTrue(drawings.keepMarks()) } else { drawings.wipeNewest() }
            XCTAssertEqual([seen.count, drawings.keeper.kept.count, homes], [0, isKept ? 1 : 0, 1], "The companion does not stay beside nothing")
            pass(2, voice: 13)
            XCTAssertEqual([seen, labels], [["Second"], ["Second"]])
            XCTAssertEqual(flown.count, 2)
            let screen = try XCTUnwrap(drawings.screens.first), note = try XCTUnwrap(drawings.keeper.note(on: TwoDisplays.pictures()))
            XCTAssertEqual(screen.taken, drawings.keeper.room(on: screen.displayFrame), "Its label keeps off what is kept")
            XCTAssertNotEqual(screen.layer, drawings.keeper.kept.first?.screen.layer)
            XCTAssertTrue(note.contains("\"Second\"") && !note.contains("wiped"), note)
            XCTAssertEqual(note.contains("\"First\""), isKept, note)
            drawings.wipeMarks()
        }
    }

    func testAllOfThemAreAlsoThoseThatWait() {
        begin()
        answer(Self.ring, Self.words[0], Self.box, Self.words[1])
        var homes = 0
        drawings.onCovered = { homes += 1 }
        pass(1, voice: 0)
        drawings.wipeMarks()
        pass(2, voice: 13)
        XCTAssertEqual([seen.count, flown.count, homes], [0, 1, 1])
    }

    func testTheCompanionGoesHomeWhenItsMarkIsCleared() {
        begin()
        answer(Self.ring, Self.words[0], Self.box, Self.words[1])
        var homes = 0
        drawings.onCovered = { homes += 1 }
        pass(1, voice: 0)
        XCTAssertTrue(drawings.eraseMark(namedIn: "Clear the First ring"))
        XCTAssertEqual(homes, 1)
        pass(2, voice: 13)
        XCTAssertEqual(seen, ["Second"])
    }
}
