import CoreGraphics
import XCTest
@testable import WispCanvas

/// Long flows that fold although some of their lines skip ahead.
final class BridgeTests: XCTestCase {
    private func problems(_ board: LaidOutBoard) -> [String] {
        board.overlaps + board.strays + board.looseEnds + board.collisions + board.coveredLabels + board.intruders
    }

    func testALineThatSkipsAheadDoesNotStopTheFold() {
        let lines = "a>b b>c c>d d>ok? ok?>e:yes ok?>note:no e>f f>g g>h h>i h>note"
        let board = layout(Board(.flow, lines, title: "Long"), in: CGSize(width: 760, height: 560))
        XCTAssertGreaterThan(board.scale, 0.8)
        XCTAssertGreaterThan(board["note"].minY, board["ok?"].maxY)
        XCTAssertEqual(problems(board), [])
    }

    func testRandomChainsWithSkipsAreSound() {
        var random = SeededRandom(seed: 21)
        var folded = 0
        for round in 0 ..< 400 {
            let count = Int.random(in: 6 ... 20, using: &random)
            let chain = (1 ..< count).map { "n\($0 - 1)>n\($0)" + ($0 % 5 == 0 ? ":then_on" : "") }
            let skips = (0 ..< Int.random(in: 1 ... 4, using: &random)).map { index -> String in
                let from = Int.random(in: 0 ..< count - 3, using: &random)
                let to = from + Int.random(in: 2 ... 6, using: &random)
                let ends = Bool.random(using: &random) ? "n\(from)>n\(min(to, count - 1))" : "n\(min(to, count - 1))>n\(from)"
                return ends + (index % 2 == 0 ? ":skip_\(index)" : "")
            }
            let size = CGSize(width: .random(in: 380 ... 1200, using: &random), height: .random(in: 320 ... 800, using: &random))
            let board = layout(Board(.flow, (chain + skips).joined(separator: " ")), in: size)
            XCTAssertEqual(problems(board), [], "round \(round): \(chain + skips) in \(size)")
            let rows = Set(board.nodes.map { Int($0.frame.midY / 40) })
            folded += rows.count > 1 ? 1 : 0
        }
        XCTAssertGreaterThan(folded, 40)
    }

    func testSettlingScalesAndCutsTheSheetToTheDrawing() {
        let whole = layout(Board(.flow, "a>b b>c", title: "Short"), in: CGSize(width: 900, height: 560))
        let settled = whole.settled(titleWidth: 60)
        XCTAssertEqual(problems(settled), [])
        XCTAssertLessThan(settled.size.height, 200)
        XCTAssertEqual(settled.scale, 1.3, accuracy: 0.001)
        XCTAssertEqual(settled.contentBounds.midX, settled.size.width / 2, accuracy: 0.6)
        XCTAssertEqual(LaidOutBoard.empty.settled(), .empty)
    }
}

private extension LaidOutBoard {
    static let empty = BoardLayout.layout(Board(), in: CGSize(width: 300, height: 200)) { _, _, _ in .zero }
}
