import CoreGraphics
import Foundation
import XCTest
@testable import WispCanvas

final class InkTests: XCTestCase {
    private let screen = CGSize(width: 1200, height: 760)

    // MARK: Contrast

    func testEveryTextHasEnoughContrast() {
        for theme in [CanvasTheme.light, .dark] {
            let papers = [theme.paper, theme.paperShade]
            var pairs = NodeKind.allCases.map { (theme.node($0).text, theme.node($0).fill) }
            pairs += (papers + [theme.card]).map { (theme.ink, $0) } + papers.map { (theme.softInk, $0) }
            for index in 0 ..< 4 {
                let (group, column) = (theme.marker(index), theme.columnMarker(index))
                for wash in papers.map({ group.tint.opacity(theme.washStrength).over($0) }) {
                    pairs += [(group.ink, wash), (theme.coral.ink, wash)]
                }
                pairs.append((theme.isHighlightBroad ? theme.onTint : theme.ink, column.tint))
            }
            pairs += papers.map { (theme.coral.ink, $0) } + [(CanvasTheme.brandPlum, CanvasTheme.brandCream), (CanvasTheme.brandPlum, CanvasTheme.brandCoral)]
            for (text, surface) in pairs { XCTAssertGreaterThanOrEqual(text.contrast(with: surface), 4.5, "\(text) on \(surface)") }
            for kind in NodeKind.allCases { XCTAssertGreaterThanOrEqual(theme.node(kind).outline.contrast(with: theme.paper), 3) }
            // Grid lines and the rules between rows stay quiet, but they have to be there.
            for surface in papers + [theme.card] { XCTAssertGreaterThanOrEqual(theme.hairline.contrast(with: surface), 1.9) }
        }
    }

    // MARK: Text

    func testMeasuredTextIsDrawnWhole() {
        let texts = ["Sputnik", "1957: Sputnik orbits the Earth", "A longer label that needs a few lines to fit", "Donaudampfschifffahrtsgesellschaft", "日本語のとても長いラベルです", ""]
        for kind in NodeKind.allCases {
            for text in texts {
                for width in [40, 112, 150, 300] as [CGFloat] {
                    let size = CanvasTheme.measure(text, kind, width)
                    let whole = InkText(text, type: .node(kind), width: width)
                    let drawn = InkText(text, type: .node(kind), width: size.width, height: size.height)
                    XCTAssertEqual(drawn.size, whole.size, "\(text) as \(kind) in \(width)")
                    XCTAssertLessThanOrEqual(size.width, width + 1)
                }
            }
        }
    }

    func testLongTitleIsCutToOneLine() {
        let title = InkText(String(repeating: "word ", count: 24), type: .title, width: 300, height: BoardLayout.titleHeight)
        XCTAssertLessThanOrEqual(title.size.width, 300)
        XCTAssertLessThanOrEqual(title.size.height, BoardLayout.titleHeight + 1)
    }

    // MARK: Strokes

    func testAStrokeIsTheSameEveryTimeAndEndsWhereItShould() {
        let route = [CGPoint(x: 10, y: 10), CGPoint(x: 200, y: 40)]
        let pen = InkPen(weight: 2, wobble: 1)
        let (first, second) = (InkStroke.line(route, pen: pen, seed: 9), InkStroke.line(route, pen: pen, seed: 9))
        XCTAssertEqual(first.points, second.points)
        XCTAssertEqual(first.points.first, route[0])
        XCTAssertEqual(first.points.last, route[1])
        XCTAssertTrue(first.path(upTo: 0).isEmpty)
        XCTAssertLessThan(first.path(upTo: 0.5).boundingBox.maxX, 110)
        XCTAssertEqual(inkSeed("node"), inkSeed("node"))
    }

    // MARK: Motion

    func testArrivalsAreQuickAndNeverStartOver() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let one = element("a", x: 0)
        let first = InkMotion().receiving([one], at: start)
        XCTAssertEqual(first.progress(of: one.key, at: start), 0)
        XCTAssertEqual(first.progress(of: one.key, at: start.addingTimeInterval(0.28)), 1)
        let many = (0 ..< 40).map { element("n\($0)", x: CGFloat($0)) }
        let second = first.settled().receiving([one] + many, at: start.addingTimeInterval(1))
        XCTAssertEqual(second.progress(of: one.key, at: start.addingTimeInterval(1)), 1)
        XCTAssertTrue(many.allSatisfy { second.progress(of: $0.key, at: start.addingTimeInterval(1.28)) == 1 })
        XCTAssertLessThanOrEqual(InkMotion.longest, 0.28)
    }

    func testAMoveStartsFromWhereTheElementIs() throws {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let moved = InkMotion().receiving([element("a", x: 0)], at: start).receiving([element("a", x: 100)], at: start)
        let middle = start.addingTimeInterval(0.1)
        let pose = try XCTUnwrap(moved.pose(of: element("a", x: 100), at: middle))
        XCTAssertTrue((1 ..< 99).contains(pose.frame.minX))
        let back = moved.receiving([element("a", x: 0)], at: middle)
        XCTAssertEqual(try XCTUnwrap(back.pose(of: element("a", x: 0), at: middle)).frame.minX, pose.frame.minX, accuracy: 0.001)
        XCTAssertNil(back.pose(of: element("a", x: 0), at: start.addingTimeInterval(1)))
    }

    func testAHighlightTravelsWithItsNode() throws {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func ring(_ x: CGFloat) -> InkElement {
            InkElement(key: .focusRing("a"), frame: CGRect(x: x, y: 0, width: 50, height: 30), host: .node("a"), parts: [])
        }
        let motion = InkMotion().receiving([element("a", x: 0)], at: start).receiving([element("a", x: 100), ring(100)], at: start)
        let middle = start.addingTimeInterval(0.1)
        XCTAssertEqual(motion.pose(of: ring(100), at: middle)?.frame, motion.pose(of: element("a", x: 100), at: middle)?.frame)
        XCTAssertNotNil(motion.pose(of: ring(100), at: middle))
    }

    private func element(_ id: String, x: CGFloat) -> InkElement {
        InkElement(key: .node(id), frame: CGRect(x: x, y: 0, width: 50, height: 30), parts: [])
    }

    // MARK: Marks

    func testLabelsStayOnTheScreenAndOffEachOther() {
        var random = SeededRandom(seed: 5)
        for _ in 0 ..< 200 {
            let marks = (0 ..< 4).map { index -> DrawCommand in
                let at = CGPoint(x: Int.random(in: 0 ... 1200, using: &random), y: Int.random(in: 0 ... 760, using: &random))
                let box = CGRect(origin: at, size: CGSize(width: 60, height: 30))
                return index % 2 == 0 ? .step(number: index, at: at, label: "Click this one") : .circle(around: box, label: "Right here")
            }
            let sheet = MarkSheet(marks: marks, size: screen, screenshot: screen, screen: 1)
            let tags = MarkLabels(bounds: CGRect(origin: .zero, size: screen)).placed(sheet.shapes)
            XCTAssertEqual(tags.count, 4)
            XCTAssertTrue(tags.allSatisfy { CGRect(origin: .zero, size: screen).contains($0.frame) })
            for (index, tag) in tags.enumerated() { XCTAssertFalse(tags[(index + 1)...].contains { $0.frame.intersects(tag.frame) }) }
        }
    }

    func testMarksAreScaledAndKeptToTheirScreen() {
        let marks: [DrawCommand] = [.box(around: CGRect(x: 200, y: 100, width: 80, height: 40)), .point(at: .zero, screen: 2), .clear]
        let shapes = MarkSheet(marks: marks, size: screen, screenshot: CGSize(width: 2400, height: 1520), screen: 1).shapes
        XCTAssertEqual(shapes.count, 1)
        XCTAssertEqual(shapes[0].anchor.midX, 120, accuracy: 0.01)
    }

    func testAPinTurnsOverNearTheTopAndNeverCoversItsSpot() {
        for (y, isAbove) in [(300, true), (20, false)] as [(CGFloat, Bool)] {
            let spot = CGPoint(x: 600, y: y)
            let shape = MarkSheet(marks: [.step(number: 1, at: spot)], size: screen, screenshot: screen, screen: 1).shapes[0]
            XCTAssertEqual(shape.anchor.midY < y, isAbove)
            XCTAssertTrue(shape.routes[0].allSatisfy { abs($0.y - y) > 7 })
        }
    }

    /// See `InkStroke.path`: the renderer draws clean edges as long as a drawing has fewer than about 7,000.
    func testABusyBoardStaysWithinOneBlockOfEdges() {
        let nodes = (0 ..< 24).map { DrawCommand.node(id: "n\($0)", text: "Step number \($0)") }
        let edges = (1 ..< 24).map { DrawCommand.edge(from: "n\($0 / 2)", to: "n\($0)", label: "goes on") }
        let board = (nodes + edges).reduce(Board(kind: .tree, title: "Busy")) { $0.applying($1) }
        let elements = BoardLayout.layout(board, in: CGSize(width: 1200, height: 760)).elements(.light)
        var count = 0
        for case let .stroke(_, path, _, _) in elements.flatMap(\.parts) { path.applyWithBlock { _ in count += 1 } }
        XCTAssertLessThan(count, 7000)
    }
}
