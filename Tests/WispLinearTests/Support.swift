import CoreGraphics
import WispCanvas
import WispVisuals
import XCTest
@testable import WispLinear

/// Reads an answer the way the app does.
func reel(_ answer: String, file: StaticString = #filePath, line: UInt = #line) throws -> Reel {
    var splitter = VisualSplitter()
    let visual = (splitter.feed(answer) + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
    XCTAssertEqual(visual.unread, [], file: file, line: line)
    let reel = Reel(try XCTUnwrap(visual.stage, file: file, line: line))
    XCTAssertEqual(reel.problems, [], file: file, line: line)
    return reel
}

func scene(_ answer: String, file: StaticString = #filePath, line: UInt = #line) throws -> StageScene {
    StageScene(try reel(answer, file: file, line: line), painters: [LinearPainter()])
}

/// A scene with one stamp in the middle of the usual blank paper.
func stamped(_ word: String, size: Double = 5, move: String = "") throws -> StageScene {
    try scene("@board sketch \"A stamp\" -4..4 -2.6..2.6\n@put s stamp \(word) 0,0 \(size)" + (move.isEmpty ? "" : "\n@move " + move))
}

extension StageScene {
    /// What this painter makes of one thing, at one moment.
    func ink(_ id: String, at time: Double = .infinity) throws -> [InkMark] {
        let figure = try XCTUnwrap(reel.frame(at: time).figure(id))
        return try XCTUnwrap(LinearPainter().marks(figure, brush), "\(id) is left to the plain painter")
    }

    var sheet: CGRect { CGRect(origin: .zero, size: size) }
}

struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

extension CGRect {
    func isClose(to other: CGRect, _ accuracy: CGFloat = 1e-6) -> Bool {
        isNull && other.isNull || abs(minX - other.minX) < accuracy && abs(minY - other.minY) < accuracy && abs(maxX - other.maxX) < accuracy && abs(maxY - other.maxY) < accuracy
    }
}
