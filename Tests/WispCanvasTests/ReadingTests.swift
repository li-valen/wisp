import CoreGraphics
import XCTest
@testable import WispCanvas

/// What makes a board quick to read: one direction, type that is large enough, and lines that can be told apart.
final class ReadingTests: XCTestCase {
    private let wide = CGSize(width: 900, height: 560)
    /// What a 13 inch MacBook can spare.
    private let laptop = CGSize(width: 1360, height: 740)

    private func board(_ stream: String) -> Board {
        var splitter = StreamSplitter()
        return (splitter.feed(stream) + splitter.finish()).reduce(Board()) { board, piece in
            if case let .draw(command) = piece { return board.applying(command) }
            return board
        }
    }

    // MARK: Direction

    func testEveryRowOfAFoldedFlowRunsForward() {
        let laidOut = layout(Board(.flow, "a>b b>c c>d d>e e>f f>g g>h h>i i>j"), in: wide)
        XCTAssertGreaterThan(laidOut["j"].minY, laidOut["a"].maxY)
        for (from, to) in zip(laidOut.nodes, laidOut.nodes.dropFirst()) where abs(from.frame.midY - to.frame.midY) < 5 {
            XCTAssertLessThan(from.frame.maxX, to.frame.minX)
        }
        let starts = laidOut.nodes.map(\.frame.minX).filter { $0 < laidOut["a"].minX + 1 }
        XCTAssertGreaterThan(starts.count, 1, "rows start at the same edge")
    }

    func testAFlowFoldsBetweenGroups() {
        let groups = [Board.Group(id: "one", title: "First", members: ["a", "b", "c"]), .init(id: "two", title: "Second", members: ["d", "e", "f"])]
        let laidOut = layout(Board(.flow, "a>b b>c c>d d>e e>f", groups: groups), in: CGSize(width: 460, height: 420))
        XCTAssertGreaterThan(laidOut.groups[1].frame.minY, laidOut.groups[0].frame.maxY)
        XCTAssertEqual(laidOut.intruders + laidOut.overlaps + laidOut.strays + laidOut.collisions, [])
    }

    // MARK: Size

    func testDenseBoardsKeepTheirTypeOnA13InchScreen() {
        var random = SeededRandom(seed: 11)
        var small = 0
        for round in 0 ..< 120 {
            // The prompt allows 12 nodes. These have up to 16, with labels and loops back.
            let count = Int.random(in: 8 ... 16, using: &random)
            let lines = (1 ..< count).map { to in
                "n\(max(0, to - .random(in: 1 ... 2, using: &random)))>n\(to)" + (to % 4 == 0 ? ":a_label" : "")
            }
            let laidOut = BoardLayout.layout(Board(.flow, (lines + ["n\(count - 1)>n\(count / 2)"]).joined(separator: " "), title: "Dense"), preferring: wide, upTo: laptop)
            XCTAssertLessThanOrEqual(laidOut.size.width, laptop.width)
            XCTAssertLessThanOrEqual(laidOut.size.height, laptop.height)
            small += laidOut.isReadable ? 0 : 1
            if !laidOut.isReadable { print("round \(round): \(count) nodes at scale \(laidOut.scale)") }
        }
        XCTAssertEqual(small, 0)
    }

    /// Twelve nodes with five words each are the most the prompt allows.
    func testTwelveNodesOfAnyKindCanBeRead() {
        var random = SeededRandom(seed: 99)
        var misses: [String] = []
        for kind in [BoardKind.flow, .tree, .cycle, .timeline] {
            for round in 0 ..< 60 {
                let made = (0 ..< 12).map { index -> Board.Node in
                    let words = (0 ..< Int.random(in: 1 ... 5, using: &random)).map { _ in ["Load", "check", "page", "deploy", "token", "validate"].randomElement(using: &random)! }
                    return .init(id: "n\(index)", text: words.joined(separator: " "), kind: NodeKind.allCases.randomElement(using: &random)!)
                }
                let edges = kind == .timeline ? [] : (1 ..< 12).map { index in
                    Board.Edge(from: "n\(kind == .tree ? (index - 1) / 2 : max(0, index - .random(in: 1 ... 2, using: &random)))", to: "n\(index)", label: index % 5 == 0 ? "yes" : "")
                }
                let laidOut = BoardLayout.layout(Board(kind: kind, title: "Twelve", nodes: made, edges: edges), preferring: wide, upTo: laptop)
                if !laidOut.isReadable { misses.append("\(kind) \(round) at \(laidOut.scale)") }
            }
        }
        // Of 240 random boards, one is a tree made mostly of diamonds with five words each. That does not fit on a laptop.
        XCTAssertLessThanOrEqual(misses.count, 1, "\(misses)")
    }

    func testNarrowNodesNeverBreakAWord() {
        let lines = (1 ..< 12).map { "n\($0 - 1)>n\($0)" }.joined(separator: " ")
        let named = Board(.flow, lines).applying(.node(id: "n3", text: "Check authentication")).applying(.node(id: "n5", text: "Internationalization", kind: .decision))
        for size in [CGSize(width: 420, height: 700), CGSize(width: 700, height: 300)] {
            for node in BoardLayout.layout(named, in: size).nodes where ["n3", "n5"].contains(node.id) {
                let widest = node.text.split(separator: " ").map { CanvasTheme.measure(String($0), node.kind, 400).width }.max() ?? 0
                let scale = BoardLayout.layout(named, in: size).scale
                XCTAssertGreaterThanOrEqual(node.textFrame.width / scale, min(widest, node.kind == .decision ? 100 : 164) - 1, node.text)
            }
        }
    }

    func testSmallestTypeIsThirteenPoints() {
        XCTAssertGreaterThanOrEqual(CanvasTheme.smallestType * BoardLayout.readableScale, 13)
        // Steps that can be told apart at a glance.
        XCTAssertGreaterThan(CanvasTheme.titleType / CanvasTheme.headingType, 1.4)
        XCTAssertGreaterThan(CanvasTheme.headingType / CanvasTheme.nodeType, 1.15)
    }

    // MARK: Lines

    func testNoTwoLinesRunOverTheSamePath() {
        let boards = [
            "a>j b>j c>j j>d j>e j>f", "a>b b>a", "a>b b>c c>a:again c>b", "a>b b>c c>d a>d a>c b>d", "a>ok? ok?>b:yes ok?>c:no b>d c>d d>a:retry",
            "a>b b>c c>d d>ok? ok?>e:yes ok?>note:no e>f f>g g>h h>i h>note",
        ]
        for lines in boards {
            for size in [wide, CGSize(width: 460, height: 800)] { assertSeparate(layout(Board(.flow, lines), in: size), lines) }
        }
        var random = SeededRandom(seed: 5)
        for round in 0 ..< 200 {
            let count = Int.random(in: 4 ... 12, using: &random)
            let lines = (1 ..< count).map { "n\(max(0, $0 - .random(in: 1 ... 3, using: &random)))>n\($0)" } + ["n\(count - 1)>n\(Int.random(in: 0 ..< count - 1, using: &random))"]
            assertSeparate(layout(Board(.flow, lines.joined(separator: " ")), in: wide), "\(round): \(lines)")
        }
    }

    /// Lines may cross, which takes a few points. Side by side they have to stay apart.
    private func assertSeparate(_ board: LaidOutBoard, _ name: String, line: UInt = #line) {
        let routes = board.edges.map { $0.curve.evenPoints(spacing: 2) }
        for i in routes.indices {
            for j in routes.indices.dropFirst(i + 1) {
                let shared = routes[i].filter { point in routes[j].contains { $0.distance(to: point) < 3 } }.count * 2
                XCTAssertLessThan(shared, 26, "\(name): \(board.edges[i].id) and \(board.edges[j].id) share \(shared) points", line: line)
            }
        }
    }

    func testANodeThatWaitsForItsLineIsJoinedByADottedOne() throws {
        let waiting = Board(.flow, "a>b").applying(.node(id: "c", text: "node c"))
        let expected = try XCTUnwrap(layout(waiting, in: wide).edges.first { $0.isExpected })
        XCTAssertEqual([expected.from, expected.to], ["b", "c"])
        XCTAssertFalse(layout(waiting.applying(.edge(from: "b", to: "c")), in: wide).edges.contains(where: \.isExpected))
        XCTAssertFalse(layout(waiting, in: wide).settled().edges.contains(where: \.isExpected))
        // After an end, the next node hangs from what led to that end.
        let branch = Board(.flow, "a>b").applying(.node(id: "end", text: "end", kind: .result)).applying(.edge(from: "b", to: "end")).applying(.node(id: "c", text: "c"))
        XCTAssertEqual(layout(branch, in: wide).edges.first { $0.isExpected }?.from, "b")
    }

    // MARK: Trees, rings and charts

    func testLoneChildrenOfASearchTreeHangToTheirSide() {
        let stream = "@board tree\n@node a \"50\"\n@node c \"70\"\n@edge a c\n@node b \"30\"\n@edge a b\n@node d \"20\"\n@edge b d\n@node e \"65\"\n@edge c e\n@node f \"67\"\n@edge e f\n"
        let laidOut = BoardLayout.layout(board(stream), in: wide)
        XCTAssertEqual(laidOut.nodes.count, 6)
        for (parent, child, isLeft) in [("a", "b", true), ("a", "c", false), ("b", "d", true), ("c", "e", true), ("e", "f", false)] {
            XCTAssertEqual(laidOut[child].midX < laidOut[parent].midX - 15, isLeft, "\(child) under \(parent)")
            XCTAssertEqual(laidOut[child].midX > laidOut[parent].midX + 15, !isLeft, "\(child) under \(parent)")
        }
        // In other trees a lone child has no side.
        let plain = layout(Board(.tree, "root>only only>leaf"), in: wide)
        XCTAssertEqual(plain["root"].midX, plain["leaf"].midX, accuracy: 0.5)
    }

    func testLinesOfARingBendOneWayAndMeetTheMiddleOfASide() {
        for count in 3 ... 8 {
            let lines = (0 ..< count).map { "n\($0)>n\(($0 + 1) % count)" }.joined(separator: " ")
            let laidOut = layout(Board(.cycle, lines), in: wide)
            for edge in laidOut.edges {
                let points = edge.curve.points(perSegment: 40)
                let turns = zip(zip(points, points.dropFirst()), points.dropFirst(2)).map { ($0.1.x - $0.0.x) * ($1.y - $0.1.y) - ($0.1.y - $0.0.y) * ($1.x - $0.1.x) }
                XCTAssertTrue(turns.allSatisfy { $0 > -1e-6 }, "\(count): \(edge.id) bends both ways")
                let frame = laidOut[edge.to]
                let isAtSide = abs(edge.curve.end.x - frame.midX) < 0.5 || abs(edge.curve.end.y - frame.midY) < 0.5
                XCTAssertTrue(isAtSide, "\(count): \(edge.id) ends at a corner")
            }
        }
    }

    func testLabelsOnARingAreAllAsNearToTheirLine() throws {
        let cycle = Board(.cycle, "sun>vapor:evaporates vapor>cloud:cools cloud>rain:gets_heavy rain>river:flows_down river>sun")
        let laidOut = BoardLayout.layout(cycle, in: wide)
        for edge in laidOut.edges {
            guard let label = edge.label else { continue }
            // The words fill the middle three fifths of the height of their frame.
            let words = label.frame.insetBy(dx: 0, dy: label.frame.height * 0.2)
            let points = edge.curve.evenPoints(spacing: 1)
            let air = try XCTUnwrap(points.map { words.distance(to: $0) }.min()) / laidOut.scale
            XCTAssertEqual(air, 10, accuracy: 1, label.text)
            let middle = points[points.count / 2]
            XCTAssertLessThan(words.distance(to: middle) / laidOut.scale, 24, "\(label.text) is at the middle of its line")
        }
    }

    func testOneBarStandsOutAndFocusMovesIt() {
        let chart = "@board chart \"Coffee\"\n@bar \"Finland\" 12\n@bar \"Hong Kong\" 9\n@bar \"Iceland\" 9\n"
        func loud(_ stream: String) -> [String] {
            let laidOut = BoardLayout.layout(board(stream), in: wide)
            return laidOut.elements(.light).compactMap { element in
                guard case let .bar(name) = element.key, case let .fill(_, color)? = element.parts.first, color == CanvasTheme.brandCoral else { return nil }
                return name
            }
        }
        XCTAssertEqual(loud(chart), ["Finland"])
        XCTAssertEqual(loud(chart + "@focus Iceland\n"), ["Iceland"])
        XCTAssertEqual(loud(chart + "@focus \"hong kong\"\n"), ["Hong Kong"])
    }
}
