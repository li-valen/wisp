import DiagramFixtures
import WispDiagram
import XCTest

final class DiagramModelTests: XCTestCase {
    func testLinesBuildADiagramInOrder() {
        let diagram = DiagramFixture.square.diagram
        XCTAssertEqual(diagram.title, "Both routes agree")
        XCTAssertEqual(diagram.objects.map(\.id), ["a", "b", "c", "d"])
        XCTAssertEqual(diagram.maps.map(\.latex), ["f", "g", "h", "k"])
        XCTAssertEqual(diagram.faces.map(\.ids), [["a", "b", "c", "d"]])
    }

    func testApplyingLeavesTheOriginalAlone() {
        let before = DiagramFixture.square.diagram
        let after = before.applying(.object(id: "e", row: 2, col: 0, latex: "E"))
        XCTAssertEqual(before, DiagramFixture.square.diagram)
        XCTAssertEqual(after.objects.count, before.objects.count + 1)
    }

    func testSendingAnObjectAgainUpdatesItInPlace() {
        let diagram = DiagramFixture.square.diagram.applying(.object(id: "a", row: 0, col: 0, latex: "A^2"))
        XCTAssertEqual(diagram.objects.map(\.id), ["a", "b", "c", "d"])
        XCTAssertEqual(diagram.objects[0].latex, "A^2")
    }

    func testSendingAMapAgainChangesItsKindAndANewLabelIsAParallelMap() {
        let first = DiagramFixture.square.diagram
        let mono = first.applying(.map(from: "a", to: "b", latex: "f", kind: .mono))
        XCTAssertEqual(mono.maps.count, 4)
        XCTAssertEqual(mono.maps[0].kind, .mono)
        XCTAssertEqual(first.applying(.map(from: "a", to: "b", latex: "f_2")).maps.count, 5)
        XCTAssertEqual(first.applying(.map(from: "a", to: "b", latex: "f", bend: 1)).maps.count, 5)
    }

    func testMapsWaitForTheirObjects() {
        let early = LineReader.diagram(#"@map a b "f""#)
        XCTAssertEqual(early.maps.count, 1)
        XCTAssertTrue(early.drawableMaps.isEmpty)
        let whole = early.applying(.object(id: "a", row: 0, col: 0, latex: "A")).applying(.object(id: "b", row: 0, col: 1, latex: "B"))
        XCTAssertEqual(whole.drawableMaps.count, 1)
    }

    func testLimitsKeepARunawayStreamSmall() {
        let many = (0 ..< 500).reduce(Diagram()) { diagram, index in
            diagram.applying(.object(id: "\(index)", row: .max - index, col: .min + index, latex: "x"))
                .applying(.map(from: "0", to: "0", latex: "\(index)", bend: .max))
                .applying(.commute(ids: ["a", "b", "\(index)"]))
        }
        XCTAssertEqual(many.objects.count, DiagramLimits.objects)
        XCTAssertEqual(many.maps.count, DiagramLimits.maps)
        XCTAssertEqual(many.faces.count, DiagramLimits.faces)
        XCTAssertTrue(many.objects.allSatisfy { DiagramLimits.cells.contains($0.row) && DiagramLimits.cells.contains($0.col) })
        XCTAssertTrue(many.maps.allSatisfy { DiagramLimits.bends.contains($0.bend) })
    }

    func testClearAndANewBoardStartOver() {
        XCTAssertEqual(DiagramFixture.square.diagram.applying(.clear), Diagram())
        XCTAssertEqual(DiagramFixture.square.diagram.applying(.board(title: "Next")), Diagram(title: "Next"))
    }
}
