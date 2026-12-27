import CoreGraphics
import XCTest
@testable import WispCanvas

/// Lines that cross or enter a frame, and whether each can still be followed.
final class CrossingTests: XCTestCase {
    private let wide = CGSize(width: 1180, height: 760)
    /// Straight line on both sides of a gap, and half of the gap.
    private let straight: CGFloat = 12
    private let halfGap: CGFloat = 5.5

    private let pipeline = """
    a>b b>c c>d d>e e>f e>g f>h f>i g>ok? h>ok? i>ok? ok?>k:no ok?>l:yes l>m m>n n>o o>p o>q p>fine? q>fine? fine?>s:no s>k \
    fine?>t:yes t>u u>v u>w w>x
    """

    // MARK: Gaps

    func testNoGapAtACrossingIsNearABend() {
        for lines in [pipeline, "a>b b>c c>d d>ok? ok?>e:yes ok?>note:no e>f f>g g>h h>i h>note"] {
            for size in [wide, CGSize(width: 900, height: 560), CGSize(width: 460, height: 900)] {
                assertGapsAreClear(BoardLayout.layout(Board(.flow, lines, title: "Gaps"), in: size), "\(size)")
            }
        }
    }

    func testRandomFoldedFlowsCanBeFollowed() {
        var random = SeededRandom(seed: 77)
        var gaps = 0
        for round in 0 ..< 250 {
            let count = Int.random(in: 8 ... 18, using: &random)
            let chain = (1 ..< count).map { "n\($0 - 1)>n\($0)" }
            let skips = (0 ..< Int.random(in: 1 ... 3, using: &random)).map { _ -> String in
                let from = Int.random(in: 0 ..< count - 3, using: &random)
                return "n\(from)>n\(min(from + Int.random(in: 2 ... 6, using: &random), count - 1))"
            }
            let (first, last) = ((0 ... count / 3).map { "n\($0)" }, (count / 3 + 1 ... count - 2).map { "n\($0)" })
            let groups = round % 3 == 0 ? [Board.Group(id: "g", title: "The first few steps", members: first), .init(id: "h", title: "And the rest", members: last)] : []
            let size = CGSize(width: .random(in: 500 ... 1200, using: &random), height: round % 2 == 0 ? 640 : 1300)
            let board = layout(Board(.flow, (chain + skips).joined(separator: " "), groups: groups), in: size)
            let problems = board.overlaps + board.strays + board.looseEnds + board.collisions + board.coveredLabels + board.intruders
            XCTAssertEqual(problems, [], "round \(round): \(skips)")
            gaps += assertGapsAreClear(board, "round \(round): \(skips)")
            if groups.isEmpty, round < 90 { assertNoSharedPath(board, "round \(round): \(skips)") }
        }
        XCTAssertGreaterThan(gaps, 10, "the boards should have crossings")
    }

    @discardableResult
    private func assertGapsAreClear(_ board: LaidOutBoard, _ name: String, line: UInt = #line) -> Int {
        let ink = BoardInk(board: board, theme: .light)
        let routes = ink.routes
        let cuts = ink.cuts(in: routes)
        for (index, places) in cuts.enumerated() {
            for place in places {
                let reach = routes[index].straightReach(around: place) / board.scale
                XCTAssertGreaterThanOrEqual(reach, straight + halfGap - 0.5, "\(name): gap in \(board.edges[index].id)", line: line)
            }
        }
        return cuts.map(\.count).reduce(0, +)
    }

    /// Two lines may cross, which takes a few points, but not run over each other.
    private func assertNoSharedPath(_ board: LaidOutBoard, _ name: String, line: UInt = #line) {
        let routes = board.edges.map { $0.curve.evenPoints(spacing: 2) }
        for i in routes.indices {
            for j in routes.indices.dropFirst(i + 1) {
                let shared = routes[i].filter { point in routes[j].contains { $0.distance(to: point) < 3 } }.count * 2
                XCTAssertLessThan(shared, 16, "\(name): \(board.edges[i].id) and \(board.edges[j].id)", line: line)
            }
        }
    }

    func testTheLineThatRunsStraightForLongerHasTheGap() {
        let long = [CGPoint(x: 0, y: 50), CGPoint(x: 400, y: 50)]
        let short = [CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 90), CGPoint(x: 260, y: 90)]
        XCTAssertEqual(long.straightReach(around: 200), 200, accuracy: 0.01)
        XCTAssertEqual(short.straightReach(around: 50), 40, accuracy: 0.01)
        let crossing = long.crossings(with: short)
        XCTAssertEqual(crossing.count, 1)
        XCTAssertEqual(crossing[0].here, 200, accuracy: 0.01)
        XCTAssertEqual(crossing[0].there, 50, accuracy: 0.01)
    }

    // MARK: Answers

    func testTheAnswersOfADecisionStandRightBesideIt() throws {
        let board = BoardLayout.layout(Board(.flow, pipeline, title: "Answers"), in: wide)
        XCTAssertGreaterThan(board["k"].minY, board["ok?"].maxY, "the answer leads to the next row")
        for edge in board.edges where edge.from.hasSuffix("?") {
            let label = try XCTUnwrap(edge.label).frame
            XCTAssertLessThan(board[edge.from].distance(to: label) / board.scale, 42, "\(edge.id)")
        }
        let no = try XCTUnwrap(board.edges.first { $0.to == "k" && $0.from == "ok?" }?.label).frame
        XCTAssertLessThan(board["ok?"].distance(to: CGPoint(x: no.minX, y: no.midY)) / board.scale, 30)
    }

    // MARK: Frames

    private let services = Board(
        .flow, "app>api api>auth api>jobs auth>users:reads jobs>queue:adds queue>log", title: "Service map",
        groups: [.init(id: "back", title: "Back end", members: ["api", "auth", "jobs"]), .init(id: "store", title: "Storage", members: ["users", "queue"])]
    )

    func testAnArrowheadNeverStandsOnTheBorderOfAFrame() {
        let backward = Board(.flow, "a>b b>c c>d d>b:again", groups: [.init(id: "g", title: "Loop", members: ["b", "c"])])
        for (name, board) in [("services", services), ("backward", backward)] {
            for size in [CGSize(width: 960, height: 540), CGSize(width: 460, height: 900)] {
                let laidOut = BoardLayout.layout(board, in: size)
                for edge in laidOut.edges {
                    guard let group = laidOut.groups.first(where: { group in laidOut.nodes.contains { $0.id == edge.to && $0.groupID == group.id } }),
                          !group.frame.contains(edge.curve.start) else { continue }
                    let (tip, way) = (edge.curve.end, edge.curve.endDirection)
                    let barbs = CGPoint(x: tip.x - way.dx * 13 * laidOut.scale, y: tip.y - way.dy * 13 * laidOut.scale)
                    XCTAssertTrue(group.frame.insetBy(dx: 5, dy: 5).contains(barbs), "\(name) in \(size): \(edge.id)")
                }
            }
        }
    }

    func testTheTitleOfAFrameIsClearOfLinesAlsoInTheNextRow() {
        let groups = [Board.Group(id: "one", title: "The first few steps", members: ["a", "b", "c"]), .init(id: "two", title: "What comes after them", members: ["d", "e", "f"])]
        for width in stride(from: CGFloat(420), through: 900, by: 60) {
            let board = BoardLayout.layout(Board(.flow, "a>b b>c c>d:then d>e e>f", groups: groups), in: CGSize(width: width, height: 460))
            XCTAssertEqual(board.coveredLabels + board.intruders + board.strays, [], "\(width)")
        }
    }
}
