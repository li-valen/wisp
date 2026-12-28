import CoreGraphics
import WispCanvas
import XCTest
@testable import WispVisuals

/// Claude uses a plot for nearly everything. A wheel on it was an egg, and three, four, five no such triangle, while the voice said "size and shape stay the same".
final class TrueShapeTests: XCTestCase {
    private func units(_ lines: String, _ ranges: String = "-1..5 -1..4") throws -> CGFloat {
        let stage = try stage("@board plot \"A\" \(ranges)\n\(lines)\nSo.\n"), room = StageRoom(stage, view: try XCTUnwrap(stage.view), paper: StageRoom.paper(for: .plot))
        return room.scale.width / room.scale.height
    }

    func testAShapeHasItsShapeOnAPlot() throws {
        for thing in ["polygon 0,0 4,0 4,3", "circle 1,1 1", "angle 1,0 0,0 0,1", "blob 0,0 1,0 1,1", "path 0,0 4,0 4,3 0,0", "cos(t),sin(t) 0..2pi", "x^2+y^2=1"] {
            XCTAssertEqual(try units("@put s \(thing)", "-1..6 -1..9"), 1, accuracy: 1e-9, thing)
        }
        XCTAssertNotEqual(try units("@put s x^2", "-1..6 -1..9"), 1, "a curve fills the paper as before")
        XCTAssertNotEqual(try units("@put s circle 1,1 1", "0..10 0..200"), 1, "that would be a thin strip")
    }

    /// Nobody sees how the units are found, and a triangle that comes later changes none.
    func testThePictureNeverChangesItsUnits() throws {
        var splitter = VisualSplitter(), visual = LiveVisual(), scales: [CGSize] = []
        for line in ["@board plot \"A\" -1..6 -1..9", "@put f x^2", "@put s polygon 0,0 4,0 4,3", "So.", "@put c circle 1,1 1", "And.", "@put g x", "Done."] {
            visual = splitter.feed(line + "\n").reduce(visual) { $0.applying($1) }
            guard let stage = visual.stage, let view = stage.view, !stage.things.isEmpty, !stage.isFrameOpen else { continue }
            scales += [StageRoom(stage, view: view, paper: StageRoom.paper(for: .plot)).scale]
        }
        XCTAssertGreaterThan(scales.count, 3)
        XCTAssertEqual(Set(scales.map { [$0.width, $0.height] }).count, 1)
        let late = try stage("@board plot \"A\" -1..6 -1..9\n@put f x^2\nSo.\n@put c circle 1,1 1\nAnd.\n")
        XCTAssertFalse(late.hasTrueUnits)
    }

    /// The big square of a moving proof was an egg, and the sign of a right angle a hook.
    func testAPathWithCornersIsDrawnWithCorners() throws {
        func isStraight(_ path: String) throws -> Bool {
            let reel = try reel("@board sketch \"A\" -1..6 -1..6\n@put A 5,5\n@put p path \(path)\nSo.\n")
            if case .line? = reel.frame(at: reel.length).figure("p")?.form { return true } else { return false }
        }
        for path in ["0,0 5,0 5,5 0,5 0,0", "0.3,0 0.3,0.3 0,0.3", "0,0 1,0 1,1 2,1 2,2", "A 0,5 2,2 A"] { XCTAssertTrue(try isStraight(path), path) }
        for path in ["0,0 1,1 2,0 3,1", "0,0 1,2 3,3"] { XCTAssertFalse(try isStraight(path), path) }
    }
}
