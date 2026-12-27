import CoreGraphics
import DiagramFixtures
import XCTest
@testable import WispDiagram

final class DiagramMotionTests: XCTestCase {
    private let size = CGSize(width: 960, height: 600)

    private func layout(_ diagram: Diagram) -> LaidOutDiagram {
        DiagramLayout.layout(diagram, in: size, typesetter: BoxTypesetter())
    }

    func testEverythingIsInWithin280Milliseconds() {
        let square = layout(DiagramFixture.square.diagram)
        let motion = DiagramMotion(square, at: 10)
        XCTAssertLessThan(motion.end - 10, 0.28)
        let scene = motion.scene(at: motion.end + 0.001, isReduced: false)
        XCTAssertEqual(scene.board, square)
        XCTAssertTrue(square.parts.allSatisfy { scene.progress[$0] == 1 })
        XCTAssertTrue(square.parts.allSatisfy { motion.scene(at: 10, isReduced: false).progress[$0] == 0 })
    }

    func testOnlyNewPartsComeInAndNothingJumps() throws {
        let moments = DiagramFixture.square.prefixes.map(layout)
        var motion = DiagramMotion(moments[4], at: 0)
        for (index, next) in moments.dropFirst(5).enumerated() {
            let now = Double(index + 1) * 0.05
            let before = motion.scene(at: now, isReduced: false)
            motion = motion.advanced(to: next, at: now)
            let after = motion.scene(at: now, isReduced: false)
            for object in before.board.objects {
                XCTAssertEqual(object.frame.midX, after.board[object.id].midX, accuracy: 0.01)
                XCTAssertEqual(before.progress[.object(object.id)], after.progress[.object(object.id)], accuracy: 0.001)
            }
        }
        let last = try XCTUnwrap(moments.last)
        XCTAssertEqual(motion.scene(at: motion.end, isReduced: false).board, last)
    }

    func testObjectsGlideWhenTheGridChanges() {
        let before = layout(LineReader.diagram("@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map a b \"f\""))
        let after = layout(LineReader.diagram("@obj a 0 0 \"AAAAAAAA\"\n@obj b 0 1 \"B\"\n@map a b \"f\""))
        let motion = DiagramMotion(before, at: 0).advanced(to: after, at: 1)
        let middle = motion.scene(at: 1 + DiagramMotion.move / 2, isReduced: false).board
        XCTAssertGreaterThan(middle["b"].midX, before["b"].midX + 1)
        XCTAssertLessThan(middle["b"].midX, after["b"].midX - 1)
        XCTAssertEqual(motion.scene(at: 1.01, isReduced: true).board, after, "Reduce Motion does not glide")
    }

    func testFocusMovesAndReachesTheMapsOfAnObject() {
        let square = DiagramFixture.square.diagram
        let motion = DiagramMotion(layout(square), at: 0).advanced(to: layout(square.applying(.focus(id: "a"))), at: 1)
        let end = motion.scene(at: motion.end, isReduced: false)
        XCTAssertEqual(motion.scene(at: 1, isReduced: false).focus.strength(of: "a"), 0, accuracy: 0.001)
        XCTAssertEqual(end.focus.strength(of: "a"), 1)
        XCTAssertEqual(end.focus.quiet, 1)
        XCTAssertEqual(layout(square.applying(.focus(id: "nope"))).focusTarget, nil)
    }

    func testAGapOpensOnlyWhenTheUpperArrowArrives() throws {
        let laidOut = layout(DiagramFixture.cube.diagram)
        let cut = try XCTUnwrap(laidOut.arrow("b2", "d2").cuts.first)
        XCTAssertEqual(cut.openness(overTip: 0, overLength: 200, scale: 1), 0)
        XCTAssertEqual(cut.openness(overTip: 1, overLength: 200, scale: 1), 1)
    }
}
