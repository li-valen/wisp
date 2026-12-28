import WispCanvas
import WispCore
import WispHandsCore
import WispVisuals
import XCTest
@testable import Wisp

/// Wisp explains a page for half a minute, and the person scrolls along with the trackpad. Everything was measured in the picture from before that.
@MainActor
final class ScrolledByHandTests: XCTestCase {
    private static let page = DeskWindow(number: 7, process: 100, frame: TwoDisplays.laptop.frame)
    private static let lines = [
        "@circle 100 100 90 30 \"First\"\n", "Here is the one.\n", "@box 400 300 300 200 \"Second\"\n", "And here is that.\n", "@point 50 50 \"There\"\n", "Then this is it.\n",
    ]
    private var time = 0.0, voice = 0, flown = 0, pointed = 0, home = 0
    private let clock = ManualClock()
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.clock = clock
        drawings.now = { [unowned self] in Date(timeIntervalSinceReferenceDate: time) }
        drawings.voice = { [unowned self] in voice }
        drawings.onCovered = { [unowned self] in home += 1 }
        return drawings
    }()
    private var onLaptop: CGPoint { CGPoint(x: TwoDisplays.laptop.frame.midX, y: TwoDisplays.laptop.frame.midY) }
    private var seen: [String] { drawings.screens.flatMap { screen in screen.seen.sorted().compactMap { screen.marks[$0].shown?.0 } } }

    private func begin(marksStay: Bool = false) {
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true, marksStay: marksStay)
        drawings.onDraw = { [unowned self] _ in flown += 1; return 0.3 }
        drawings.onPoint = { [unowned self] _ in pointed += 1 }
    }

    private func answer(_ lines: [String]) {
        lines.forEach { _ = drawings.words(in: $0) }
        _ = drawings.finish()
    }

    private func pass(_ seconds: Double, voice: Int? = nil) {
        if let voice { self.voice = voice }
        for _ in 0 ..< Int((seconds / 0.04).rounded(.up)) {
            time += 0.04
            drawings.tellNext()
        }
    }

    // MARK: - Scrolling

    func testNothingIsShownAnyMoreWhereThingsUsedToBe() {
        begin()
        answer(Self.lines)
        pass(1, voice: 0)
        XCTAssertEqual(seen, ["First"])
        XCTAssertTrue(drawings.isAhead)
        drawings.scrolled(at: onLaptop)
        XCTAssertEqual(seen, [])
        XCTAssertEqual(home, 1, "the ember stands beside nothing any more")
        XCTAssertFalse(drawings.isAhead)
        pass(2, voice: 12)
        pass(2, voice: 25)
        XCTAssertEqual([flown, pointed], [1, 0])
    }

    /// What Claude sends after that was still measured in the old picture.
    func testLaterLinesAreAboutTheOldPictureAsWell() {
        begin()
        _ = drawings.words(in: Self.lines[0] + Self.lines[1])
        pass(1, voice: 0)
        drawings.scrolled(at: onLaptop)
        answer(Array(Self.lines[2...]))
        pass(2, voice: 25)
        XCTAssertEqual([flown, pointed], [1, 0])
    }

    /// Another window beside it, and another display.
    func testElsewhereItChangesNothing() {
        let half = DeskWindow(number: 8, process: 200, frame: CGRect(x: 1200, y: 0, width: 300, height: 982)), page = DeskWindow(number: 7, process: 100, frame: CGRect(x: 0, y: 0, width: 1200, height: 982))
        for place in [CGPoint(x: 1300, y: 400), CGPoint(x: TwoDisplays.monitor.frame.midX, y: TwoDisplays.monitor.frame.midY)] {
            (flown, pointed, voice, home) = (0, 0, 0, 0)
            begin()
            drawings.looked(at: [half, page])
            answer(Self.lines)
            pass(1, voice: 0)
            drawings.scrolled(at: place)
            XCTAssertEqual(seen, ["First"])
            pass(2, voice: 12)
            pass(2, voice: 25)
            XCTAssertEqual([flown, pointed, home], [2, 1, 0])
            drawings.stop()
        }
    }

    /// While Wisp or Claude Code scrolls in a window behind, the pointer is over the page that they read.
    func testTheWheelThatWispTurnsMovesNothingHere() throws {
        let watch = ScrollWatch()
        var scrolled = 0
        watch.onScroll = { _ in scrolled += 1 }
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -40, wheel2: 0, wheel3: 0))
        watch.saw(try XCTUnwrap(NSEvent(cgEvent: wheel)))
        XCTAssertEqual(scrolled, 1, "It is theirs")
        wheel.setIntegerValueField(.eventSourceUserData, value: HandsEventTag.value)
        watch.saw(try XCTUnwrap(NSEvent(cgEvent: wheel)))
        XCTAssertEqual(scrolled, 1)
    }

    // MARK: - Windows

    func testNobodyPointsAtAWindowThatIsGone() {
        for windows in [[], [DeskWindow(number: 7, process: 100, frame: Self.page.frame.offsetBy(dx: 200, dy: 0))]] {
            (pointed, voice) = (0, 0)
            begin()
            drawings.looked(at: [Self.page])
            answer(["Here is the one.\n", "@point 50 50 \"There\"\n", "And here is that.\n"])
            XCTAssertTrue(drawings.isAhead, "the windows are watched for it")
            drawings.looked(at: windows)
            pass(1, voice: 12)
            XCTAssertEqual(pointed, 0)
            XCTAssertFalse(drawings.isAhead)
        }
        begin()
        drawings.looked(at: [Self.page])
        answer(["Here is the one.\n", "@point 50 50 \"There\"\n", "And here is that.\n"])
        drawings.looked(at: [Self.page])
        pass(1, voice: 12)
        XCTAssertEqual(pointed, 1, "it is where it was")
    }

    // MARK: - A check of a proof

    func testInACheckTheEmberGoesHomeWithTheMarks() {
        for act in ["scroll", "app"] {
            (home, flown, voice) = (0, 0, 0)
            begin(marksStay: true)
            drawings.answer.app = 1
            answer(Array(Self.lines[..<4]))
            pass(1, voice: 0)
            if act == "scroll" { drawings.scrolled(at: onLaptop) } else { drawings.appActivated(2) }
            pass(2, voice: 12)
            XCTAssertEqual(seen, [], act)
            XCTAssertEqual(home, 1, act)
        }
    }

    // MARK: - The dark around a spotlight

    private func spotlit() async throws {
        begin()
        answer(["@spotlight 400 300 300 200 \"Second\"\n", "Here is the one.\n"])
        for _ in 0 ..< 400 where drawings.screens.flatMap(\.notes.values).contains(where: { $0.sheet == nil }) { try await Task.sleep(for: .milliseconds(5)) }
        pass(2, voice: 11)
        XCTAssertTrue(drawings.isDark)
    }

    private func passes(_ seconds: Double) async throws {
        for _ in 0 ..< 200 where clock.sleeping == 0 { try await Task.sleep(for: .milliseconds(5)) }
        clock.advance(by: .seconds(seconds))
        try await Task.sleep(for: .milliseconds(50))
    }

    func testItIsLightAgainSoonAfterTheVoice() async throws {
        try await spotlit()
        drawings.voiceEnded()
        try await passes(1.4)
        XCTAssertTrue(drawings.isDark)
        try await passes(0.2)
        XCTAssertFalse(drawings.isDark)
    }

    /// Before that, it is the first thing that Escape takes away, also with a board open.
    func testEscapeEndsIt() async throws {
        try await spotlit()
        _ = drawings.open(LiveVisual(ink: Board(title: "Beside", nodes: [.init(id: "a", text: "One")])), id: UUID(), isPinned: false)
        drawings.voiceEnded()
        _ = drawings.escape(over: nil, after: SilencingEsc())
        XCTAssertFalse(drawings.isDark)
        XCTAssertEqual(drawings.boards.count, 1)
        _ = drawings.escape(over: nil, after: SilencingEsc())
        XCTAssertEqual(drawings.boards.count, 0)
    }
}
