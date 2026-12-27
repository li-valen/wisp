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
