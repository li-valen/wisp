import CoreGraphics
import XCTest
@testable import WispCanvas

/// The highlight, the order in which things appear, and the sheet around them.
final class FocusTests: XCTestCase {
    private let wide = CGSize(width: 900, height: 560)
    private let lines = "a>b b>ok? ok?>c:yes ok?>d:no d>ok?:again"

    func testTheHighlightKeepsClearOfTheEdgeAndOfEveryLine() throws {
        for id in ["a", "b", "ok?", "c", "d"] {
            for size in [wide, CGSize(width: 460, height: 800)] {
                for laidOut in [BoardLayout.layout(Board(.flow, lines, title: "Focus").applying(.focus(id: id)), in: size)].flatMap({ [$0.growing(), $0.settled()] }) {
                    let ink = BoardInk(board: laidOut, theme: .light)
                    let halo = try XCTUnwrap(ink.halo(of: id))
                    let sheet = CGRect(origin: .zero, size: laidOut.size)
                    XCTAssertTrue(sheet.insetBy(dx: 16, dy: 16).contains(halo.boundingBoxOfPath), "\(id) in \(size)")
                    for element in ink.lines {
                        for case let .stroke(stroke, _, _, _) in element.parts {
                            XCTAssertFalse(stroke.points.contains { halo.contains($0) }, "\(element.key) runs over the highlight of \(id)")
                        }
                    }
                }
            }
        }
    }

    // MARK: One outline at a time

    func testANodeThatArrivesInFocusHasOnlyTheRing() {
        let board = Board(.flow, lines, title: "Focus")
        for (focus, hasOutline) in [(nil, true), ("b", false)] as [(String?, Bool)] {
            let shown = focus.map { board.applying(.focus(id: $0)) } ?? board
            let keys = Set(BoardLayout.layout(shown, in: wide).elements(.light).map(\.key))
            XCTAssertEqual(keys.contains(.outline("b")), hasOutline)
            XCTAssertEqual(keys.contains(.focusRing("b")), !hasOutline)
            XCTAssertTrue(keys.contains(.outline("a")))
        }
    }

    func testAnOutlineComesWithItsNodeAndGivesWayToTheRing() throws {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let board = Board(.flow, lines, title: "Focus")
        let plain = BoardLayout.layout(board, in: wide).elements(.light)
        let motion = InkMotion().receiving(plain, at: start)
        for step in 1 ... 20 {
            let now = start.addingTimeInterval(Double(step) * 0.014)
            for id in ["a", "b", "ok?", "c", "d"] { XCTAssertEqual(motion.progress(of: .outline(id), at: now), motion.progress(of: .node(id), at: now)) }
        }
        let focused = BoardLayout.layout(board.applying(.focus(id: "b")), in: wide).elements(.light)
        let next = motion.settled().receiving(focused, at: start.addingTimeInterval(1))
        let soon = start.addingTimeInterval(1.05)
        XCTAssertEqual(next.progress(of: .node("b"), at: soon), 1, "the node stays")
        XCTAssertTrue((0.1 ..< 1).contains(next.progress(of: .focusRing("b"), at: soon)), "while the ring is drawn")
        XCTAssertFalse(next.elements.contains { $0.key == .outline("b") }, "and the plain outline fades")
    }

    // MARK: Words come with their shape

    func testWordsAreNeverLaterThanTheirShape() {
        for step in 0 ... 100 {
            let progress = CGFloat(step) / 100
            let words = InkElement.ramp(progress, InkElement.wordsWindow)
            let outline = InkElement.eased(InkElement.part(progress, of: 0 ... 0.9))
            // The outline may lead by a stroke's width, never by a box.
            XCTAssertGreaterThanOrEqual(words, outline - 0.17, "at \(progress)")
            if progress >= 0.22 { XCTAssertEqual(words, 1) }
        }
        XCTAssertLessThan(CanvasTheme.arrival * Double(InkElement.wordsWindow.upperBound), 0.05, "words are whole within three frames")
    }

    func testWordsGoBeforeLinesWhenManyThingsArriveTogether() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let elements = BoardLayout.layout(Board(.flow, lines, title: "Order"), in: wide).elements(.light)
        let motion = InkMotion().receiving(elements, at: start)
        let soon = start.addingTimeInterval(0.05)
        let (title, node) = (motion.progress(of: .title, at: soon), motion.progress(of: .node("a"), at: soon))
        let line = Board.Edge.ID(from: "a", to: "b")
        XCTAssertGreaterThanOrEqual(title, node)
        XCTAssertGreaterThan(node, motion.progress(of: .edge(line), at: soon))
        XCTAssertEqual(motion.progress(of: .edge(line), at: soon), motion.progress(of: .head(line), at: soon))
    }

    // MARK: The sheet

    func testAGrowingSheetHugsItsContentAndLeavesNodesInPlace() {
        let steps = ["a>b", "a>b b>c", "a>b b>c c>d"].map { layout(Board(.flow, $0, title: "Grow"), in: wide).growing() }
        for (old, new) in zip(steps, steps.dropFirst()) {
            XCTAssertGreaterThan(new.size.width, old.size.width)
            for node in old.nodes { XCTAssertEqual(node.frame, new[node.id], node.id) }
        }
        XCTAssertLessThan(steps[0].size.height, 200)
    }

    func testHeadingsFitTheRoomMadeForThem() {
        for title in ["Memory", "Local disk", "WWW", "What it costs over a year", "Ill", "Internationalization"] {
            for width in [90, 126, 240] as [CGFloat] {
                let room = BoardLayout.heading(title, width: width, measure: CanvasTheme.measure).size
                let drawn = InkText(title, type: .heading, width: room.width, isCentered: false).size
                XCTAssertLessThanOrEqual(drawn.height, room.height + 1, title)
                XCTAssertLessThanOrEqual(room.width, width + 2, title)
            }
        }
    }
}
