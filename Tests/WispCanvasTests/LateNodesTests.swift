import XCTest
@testable import WispCanvas

/// What comes when a board can be seen already finds a place around the rest.
final class LateNodesTests: XCTestCase {
    private func board(_ lines: String) -> Board {
        var splitter = StreamSplitter()
        return (splitter.feed(lines + "\n") + splitter.finish()).reduce(Board()) { board, piece in if case let .draw(command) = piece { board.applying(command) } else { board } }
    }
    private let room = CGSize(width: 900, height: 700)
    private let start = "@board flow \"Loop\"\n@node a \"Take a list\" start\n@node b \"One item or none?\" decision\n@node c \"Pick a pivot\"\n@edge a b\n@edge b c \"no\"\n"

    private func laid(_ board: Board) -> LaidOutBoard { BoardLayout.layout(board, preferring: CGSize(width: 700, height: 400), upTo: room).finished() }

    func testWhatIsThereStaysAndTheRestIsClearOfIt() throws {
        let old = laid(board(start)), later = board(start + "@edge c a \"again\"\n@node d \"Sort each side\"\n@node e \"Done\" result\n@edge c d\n@edge d e\n@edge a e\n")
        let next = try XCTUnwrap(old.continued(with: later, upTo: room))
        XCTAssertEqual(Array(next.nodes.prefix(3)), old.nodes)
        XCTAssertEqual(next.scale, old.scale)
        XCTAssertEqual(next.nodes.count, 5)
        XCTAssertEqual(Set(next.edges.map(\.id)), Set(later.edges.map(\.id)))
        for (index, node) in next.nodes.enumerated() {
            XCTAssertTrue(CGRect(origin: .zero, size: next.size).contains(node.frame))
            for other in next.nodes.dropFirst(index + 1) { XCTAssertFalse(node.frame.intersects(other.frame), "\(node.id) on \(other.id)") }
            for edge in next.edges where edge.from != node.id && edge.to != node.id {
                XCTAssertFalse(edge.curve.points().contains { node.frame.contains($0) }, "\(edge.id) runs through \(node.id)")
            }
        }
        for edge in next.edges {
            let (from, to) = (next.nodes.first { $0.id == edge.from }!.frame, next.nodes.first { $0.id == edge.to }!.frame)
            XCTAssertTrue(from.insetBy(dx: -1, dy: -1).contains(edge.curve.start), "\(edge.id) starts at \(edge.curve.start), node \(from)")
            XCTAssertTrue(to.insetBy(dx: -1, dy: -1).contains(edge.curve.end), "\(edge.id) ends at \(edge.curve.end), node \(to)")
        }
    }

    func testWithoutRoomOrWithOtherWordsItIsLaidOutAnew() {
        let old = laid(board(start))
        XCTAssertNil(old.continued(with: board(start + "@node d \"More\"\n"), upTo: old.size))
        XCTAssertNil(old.continued(with: board(start + "@node a \"Take two lists\"\n"), upTo: room))
    }

    func testAWayAroundKeepsOffTheOthers() throws {
        let frames = [CGRect(x: 0, y: 0, width: 80, height: 40), CGRect(x: 120, y: 0, width: 80, height: 40), CGRect(x: 240, y: 0, width: 80, height: 40)]
        let way = try XCTUnwrap(LateRoute(around: frames, air: 16).way(from: frames[2], to: frames[0]))
        XCTAssertEqual(way.count, 4)
        XCTAssertTrue(way.dropFirst().dropLast().allSatisfy { $0.y < 0 || $0.y > 40 })
    }
}
