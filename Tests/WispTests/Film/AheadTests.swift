import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// The companion sets out as soon as a place is known, and the line waits until it is certain which words are meant.
@MainActor
final class AheadTests: XCTestCase {
    private static let mark = "@marker 200 322 200 18 \"a tun\"\n", box = "@box 400 500 300 200 \"Second\"\n", point = "@point 60 14 \"start here\"\n"
    private nonisolated static let page = ReadPage(size: CGSize(width: 1512, height: 982), lines: [
        words("Safari File Edit View History Window Help", x: 40, y: 8), words("A tardigrade that dries out curls into a small ball now", x: 100, y: 300),
        words("and its metabolism drops to less than one percent of normal", x: 100, y: 324),
    ])

    private nonisolated static func words(_ line: String, x: CGFloat, y: CGFloat) -> [ReadWord] {
        line.split(separator: " ").reduce(into: [ReadWord]()) { words, word in
            words.append(ReadWord(String(word), CGRect(x: (words.last?.frame.maxX ?? x - 7) + 7, y: y, width: CGFloat(word.count) * 7, height: 16)))
        }
    }

    private var time = 0.0, voice = 0
    private var ahead: [Drawings.Way] = [], drawn: [PenJob] = [], pointed: [PointTarget] = [], home = 0
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.now = { [unowned self] in Date(timeIntervalSinceReferenceDate: time) }
        drawings.voice = { [unowned self] in voice }
        drawings.onCovered = { [unowned self] in home += 1 }
        return drawings
    }()

    private func begin() {
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        drawings.answer.reading.pages = [1: Self.page]
        drawings.onSetOut = { [unowned self] in ahead += [$0] }
        drawings.onDraw = { [unowned self] in drawn += [$0]; return 0.3 }
        drawings.onPoint = { [unowned self] in pointed += [$0] }
    }

    private func pass(_ seconds: Double, voice: Int? = nil) {
        if let voice { self.voice = voice }
        for _ in 0 ..< Int((seconds / 0.04).rounded(.up)) {
            time += 0.04
            drawings.tellNext()
        }
    }

    private func hear(_ piece: String) {
        _ = drawings.words(in: piece)
        drawings.wordsCame()
    }

    private var hasInk: Bool { drawings.screens.contains { screen in screen.cues.contains { $0.pen != nil } } }

    func testItSetsOutBeforeTheSentenceAndDrawsAfterIt() throws {
        begin()
        hear(Self.mark)
        XCTAssertEqual(ahead.count, 1, "with the place, and not a moment later")
        XCTAssertTrue(drawings.isPenBusy, "No step calls it away")
        hear("The tardigrade dries out")
        pass(1)
        XCTAssertEqual([ahead.count, drawn.count], [1, 0], "Once, and nothing is drawn")
        XCTAssertFalse(hasInk)
        XCTAssertFalse(drawings.isShowing && !drawings.isAboutToShow)
        hear(" and curls into a ball.\n")
        XCTAssertEqual(drawn.count, 1, "as soon as the sentence is there")
        XCTAssertTrue(hasInk)
        guard case let .drawing(guess) = ahead[0] else { return XCTFail("\(ahead)") }
        XCTAssertLessThan(guess.pen.nib(at: 0).gap(to: drawn[0].pen.nib(at: 0)), 120, "The words are a line above")
        XCTAssertNotEqual(guess, drawn[0])
        XCTAssertEqual(home, 0)
    }

    /// A place in the menu bar is looked up as well.
    func testItSetsOutToAMenuAsWell() {
        begin()
        hear(Self.point + "Open the")
        pass(0.4)
        XCTAssertEqual(ahead, [.pointing(PointTarget(x: 60, y: 14, label: "start here", screen: 1))])
        XCTAssertEqual(pointed.count, 0)
        hear(" File menu.\n")
        XCTAssertEqual(pointed.count, 1)
        XCTAssertNotEqual(pointed.first?.x, 60, "It is the menu that the sentence names")
        XCTAssertEqual(home, 0)
    }

    func testTheSecondWaitsForItsWords() {
        begin()
        hear(Self.mark + "It curls into a small ball. \n" + Self.box)
        pass(3, voice: 3)
        XCTAssertEqual([ahead.count, drawn.count], [1, 1], "The voice is still at the first one")
        pass(1, voice: 21)
        XCTAssertEqual([ahead.count, drawn.count], [2, 1])
        hear("And that is the rest.\n")
        XCTAssertEqual([ahead.count, drawn.count], [2, 2])
    }

    // MARK: Nothing comes of it

    func testItComesBackFromWhatWasScrolledAway() throws {
        begin()
        hear(Self.mark)
        XCTAssertEqual(home, 0)
        drawings.scrolled(at: CGPoint(x: TwoDisplays.laptop.frame.midX, y: TwoDisplays.laptop.frame.midY))
        XCTAssertEqual(home, 1, "What it was for has moved away")
        hear("It curls into a small ball. \n")
        pass(1)
        XCTAssertEqual([ahead.count, drawn.count, home], [1, 0, 1])
        XCTAssertFalse(drawings.isPenBusy)
    }

    func testAnAnswerThatIsStoppedOnTheWayLeavesNothing() {
        begin()
        hear(Self.mark + "The tardigrade dries")
        drawings.stop()
        XCTAssertEqual(home, 1)
        pass(1)
        XCTAssertEqual(drawn.count, 0)
        XCTAssertFalse(drawings.screens.hasMarks)
        XCTAssertNil(drawings.answer.ahead)
    }

    /// The keys are held for a moment, and it flies home for that.
    func testAfterAHoldItSetsOutOnceMore() {
        begin()
        hear(Self.mark + "The tardigrade dries")
        drawings.pause()
        pass(1)
        XCTAssertEqual(ahead.count, 1)
        drawings.goesOn()
        XCTAssertEqual([ahead.count, drawn.count], [2, 0])
        hear(" out and curls into a small ball.\n")
        XCTAssertEqual([ahead.count, drawn.count], [2, 1])
    }

    /// The mark comes by itself then.
    func testAHiddenCompanionGoesNowhere() {
        drawings.marksPlaces = true
        begin()
        hear(Self.mark + "The tardigrade dries")
        pass(0.4)
        XCTAssertEqual(ahead.count, 0)
    }

    /// With its picture still being looked at, nobody knows which shape the mark gets.
    func testWithoutThePictureItWaits() {
        begin()
        drawings.answer.reading.unseen = [1]
        hear(Self.mark + "The tardigrade dries")
        pass(0.4)
        XCTAssertEqual(ahead.count, 0)
        drawings.answer.reading.unseen = []
        pass(0.04)
        XCTAssertEqual(ahead.count, 1)
    }

    /// An excuse is never heard, and as long as an answer can be one, nothing of it is drawn.
    func testItSetsOutForWhatIsHeldBack() {
        begin()
        drawings.holdsBack("@marker 200 322 2")
        XCTAssertEqual(ahead.count, 0, "The line goes on")
        drawings.holdsBack(Self.mark)
        drawings.comesBack()  // something else has gone from the screen
        drawings.holdsBack(Self.mark + "The tardigrade")
        XCTAssertEqual([ahead.count, home], [1, 0])
        XCTAssertFalse(hasInk)
        XCTAssertFalse(drawings.screens.hasMarks, "and nobody takes it for a mark")
        hear(Self.mark + "The tardigrade dries out and curls into a small ball.\n")
        pass(0.04)
        XCTAssertEqual([ahead.count, drawn.count, home], [1, 1, 0])
        XCTAssertTrue(hasInk)
    }

    /// The page was scrolled meanwhile, so nothing is marked.
    func testItComesBackIfTheMarkIsNoneInTheEnd() {
        begin()
        drawings.holdsBack(Self.mark)
        drawings.answer.isBlind = true
        hear(Self.mark + "The tardigrade dries out.\n")
        XCTAssertEqual([ahead.count, drawn.count, home], [1, 0, 1])
    }

    func testItComesBackFromAnExcuse() {
        for line in [Self.mark, Self.point] {
            begin()
            home = 0
            drawings.holdsBack(line + "I can't tell")
            drawings.holdsBack(nil)
            XCTAssertEqual([home, drawn.count, pointed.count], [1, 0, 0])
            XCTAssertNil(drawings.answer.ahead)
        }
        XCTAssertEqual(ahead.count, 2)
    }
}
