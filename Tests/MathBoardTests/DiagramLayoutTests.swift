import CoreGraphics
import XCTest
@testable import WispCanvas

final class DiagramLayoutTests: XCTestCase {
    private let wide = CGSize(width: 800, height: 520)

    private func layout(_ diagram: MathBoard, in size: CGSize? = nil) -> LaidOutDiagram {
        DiagramLayout.layout(diagram, in: size ?? wide, typesetter: BoxTypesetter())
    }

    private func layout(_ stream: String) -> LaidOutDiagram { layout(MathBoard(stream: stream)) }

    // MARK: Soundness

    func testEveryFixtureIsSoundAtEverySizeWithEveryTypesetter() {
        let sizes = [wide, CGSize(width: 260, height: 440), CGSize(width: 900, height: 260)]
        let typesetters: [any DiagramTypesetter] = [BoxTypesetter(), MathTypesetter(), BoxTypesetter(letter: 5.4, height: 42)]
        for fixture in DiagramFixture.all {
            for size in sizes {
                for (index, typesetter) in typesetters.enumerated() {
                    let laidOut = DiagramLayout.layout(fixture.diagram, in: size, typesetter: typesetter)
                    assertSound(laidOut, "\(fixture.name) in \(size) with \(index)")
                    assertSound(laidOut.settled(), "\(fixture.name) settled in \(size) with \(index)")
                }
            }
        }
    }

    func testEveryMomentOfEveryStreamIsSound() {
        for fixture in DiagramFixture.all {
            for (count, prefix) in fixture.prefixes.enumerated() {
                assertSound(layout(prefix), "\(fixture.name) after \(count) lines")
            }
        }
    }

    func testRandomDiagramsAreSound() {
        var random = DiagramRandom(seed: 55)
        var bad: [String] = []
        for round in 0 ..< 400 {
            let diagram = MathBoard.random(using: &random)
            let size = CGSize(width: .random(in: 260 ... 840, using: &random), height: .random(in: 200 ... 560, using: &random))
            let problems = problems(in: layout(diagram, in: size))
            if !problems.isEmpty { bad.append("\(round): \(problems.prefix(2).joined(separator: ", "))") }
        }
        XCTAssertTrue(bad.isEmpty, "\(bad.count) of 400: \(bad.prefix(8).joined(separator: " | "))")
    }

    // MARK: Grid

    func testRowsShareAnAxisAndColumnsShareACenter() throws {
        let laidOut = layout(DiagramFixture.long.diagram)
        for (left, right) in [("a", "b"), ("c", "d")] { XCTAssertEqual(laidOut[left].midY, laidOut[right].midY, accuracy: 0.01) }
        for (top, bottom) in [("a", "c"), ("b", "d")] { XCTAssertEqual(laidOut[top].midX, laidOut[bottom].midX, accuracy: 0.01) }
        for ends in [("a", "b"), ("c", "d")] {
            let arrow = try laidOut.arrow(ends.0, ends.1)
            XCTAssertEqual(arrow.start.y, arrow.end.y, accuracy: 0.01)
        }
    }

    func testAWideObjectWidensItsOwnColumnOnly() {
        let row = #"@obj b 0 1 "B"\#n@obj c 0 2 "C"\#n@obj d 0 3 "D"\#n"#
        let (narrow, broad) = (layout("@obj a 0 0 \"A\"\n" + row), layout("@obj a 0 0 \"AAAAAAAAAAAA\"\n" + row))
        XCTAssertGreaterThan(broad["b"].midX - broad["a"].midX, narrow["b"].midX - narrow["a"].midX + 20)
        XCTAssertEqual(broad["d"].midX - broad["c"].midX, narrow["d"].midX - narrow["c"].midX, accuracy: 0.01)
    }

    func testALongLabelMakesItsArrowLongEnough() throws {
        let laidOut = layout("@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map a b \"abcdefghijklmnop\"")
        let arrow = try laidOut.arrow("a", "b")
        XCTAssertGreaterThan(arrow.route.length, try XCTUnwrap(arrow.label).frame.width)
    }

    func testArrowsStopTheSameDistanceFromEveryLabel() throws {
        let laidOut = layout(DiagramFixture.exact.diagram)
        let gaps = laidOut.arrows.flatMap { [laidOut[$0.id.from].gap(to: $0.start), laidOut[$0.id.to].gap(to: $0.end)] }
        XCTAssertEqual(try XCTUnwrap(gaps.min()), try XCTUnwrap(gaps.max()), accuracy: 0.5)
        XCTAssertGreaterThan(gaps[0], 4)
    }

    func testCountingFromOneOrLeavingAWholeRowOutChangesNothingMuch() {
        let zero = layout("@obj a 0 0 \"A\"\n@obj b 1 1 \"B\"\n@map a b \"f\"")
        let one = layout("@obj a 1 1 \"A\"\n@obj b 2 2 \"B\"\n@map a b \"f\"")
        XCTAssertEqual(zero.objects.map(\.frame), one.objects.map(\.frame))
        let far = MathBoard().applying(.obj(id: "a", row: -40, col: 7, latex: "A")).applying(.obj(id: "b", row: 900, col: 90000, latex: "B"))
        assertSound(layout(far.applying(.map(from: "a", to: "b", latex: "f"))), "far apart")
    }

    func testTwoObjectsInOneCellSitSideBySide() {
        let laidOut = layout("@obj a 0 0 \"A\"\n@obj b 0 0 \"B\"\n@obj c 0 1 \"C\"\n@map a b \"f\"\n@map b c \"g\"")
        assertSound(laidOut, "same cell")
        XCTAssertLessThan(laidOut["a"].maxX, laidOut["b"].minX)
    }

    // MARK: Labels

    func testSquareLabelsAreOnTheOutside() throws {
        let laidOut = layout(DiagramFixture.square.diagram)
        func label(_ from: String, _ to: String) throws -> CGRect { try XCTUnwrap(laidOut.arrow(from, to).label).frame }
        XCTAssertLessThan(try label("a", "b").maxY, laidOut["a"].midY)
        XCTAssertGreaterThan(try label("c", "d").minY, laidOut["c"].midY)
        XCTAssertLessThan(try label("a", "c").maxX, laidOut["a"].midX)
        XCTAssertGreaterThan(try label("b", "d").minX, laidOut["b"].midX)
    }

    func testALabelSideIsSeenAlongTheArrow() throws {
        for (from, to) in [("a", "b"), ("b", "a")] {
            for side in LabelSide.allCases {
                let laidOut = layout("@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map \(from) \(to) \"f\" \(side.rawValue)")
                let isAbove = try XCTUnwrap(laidOut.arrow(from, to).label).frame.midY < laidOut["a"].midY
                XCTAssertEqual(isAbove, (from == "a") == (side == .left), "\(from)>\(to) \(side)")
            }
        }
    }

    /// The three maps between the middle rows of the snake are read as a row.
    func testMapsSideBySideHaveTheirLabelsOnTheSameSide() throws {
        let laidOut = layout(DiagramFixture.snake.diagram)
        for (from, to) in [("a", "a2"), ("b", "b2"), ("c", "c2")] {
            XCTAssertGreaterThan(try XCTUnwrap(laidOut.arrow(from, to).label).frame.minX, laidOut[from].midX, from)
        }
    }

    /// The label of the connecting map must not seem to belong to a map that it crosses.
    func testTheConnectingLabelIsInTheMiddleOfAFreeStretch() throws {
        let laidOut = layout(DiagramFixture.snake.diagram)
        let label = try XCTUnwrap(laidOut.arrow("kc", "qa").label).frame
        let nearest = ["a", "b", "c"].map { abs(laidOut[$0].midX - label.midX) }.min() ?? 0
        XCTAssertGreaterThan(nearest, 36 * laidOut.scale)
        for name in ["a", "b", "c"] {
            XCTAssertGreaterThan(try XCTUnwrap(laidOut.arrow(name, name + "2").label).frame.gap(to: label.midpoint), 24 * laidOut.scale, name)
        }
    }

    func testAWaveAsALabelIsTheSignOfAnIsomorphism() throws {
        for latex in [#"\sim"#, #"\cong"#, #"\simeq"#] {
            let named = try layout("@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map a b \"\(latex)\"").arrow("a", "b")
            let kind = try layout("@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map a b iso").arrow("a", "b")
            XCTAssertNil(named.label, latex)
            XCTAssertEqual(named.sign, kind.sign, latex)
            XCTAssertNotNil(named.sign, latex)
        }
    }

    // MARK: Bends, parallel maps, loops

    func testBendGoesToTheLeftOfTheArrowAndFurtherWithTheNumber() throws {
        func rise(_ bend: Int) throws -> CGFloat {
            let laidOut = layout("@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map a b \"f\" bend \(bend)")
            return try laidOut.axis("a") - laidOut.arrow("a", "b").middle.y
        }
        XCTAssertEqual(try rise(0), 0, accuracy: 0.01)
        XCTAssertGreaterThan(try rise(1), 9)
        XCTAssertGreaterThan(try rise(2), try rise(1) + 6)
        XCTAssertLessThan(try rise(-1), -9)
    }

    func testParallelMapsAreEvenLinesWithTheirLabelsOutside() throws {
        let laidOut = layout("@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map a b \"f\"\n@map a b \"g\"")
        let (f, g) = (try laidOut.arrow("a", "b", "f"), try laidOut.arrow("a", "b", "g"))
        XCTAssertEqual(f.start.y, f.end.y, accuracy: 0.01)
        XCTAssertGreaterThan(g.start.y - f.start.y, 11 * laidOut.scale)
        XCTAssertEqual((f.start.y + g.start.y) / 2, laidOut.axis("a"), accuracy: 0.1)
        XCTAssertLessThan(try XCTUnwrap(f.label).frame.maxY, f.start.y)
        XCTAssertGreaterThan(try XCTUnwrap(g.label).frame.minY, g.start.y)
    }

    func testOppositeAndTripleMapsKeepApart() throws {
        let back = layout("@obj a 0 0 \"A\"\n@obj b 1 0 \"B\"\n@map a b \"f\"\n@map b a \"g\"")
        XCTAssertGreaterThan(abs(try back.arrow("a", "b").start.x - back.arrow("b", "a").start.x), 11 * back.scale)
        assertSound(back, "there and back")
        let triple = layout("@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map a b \"f\"\n@map a b \"g\"\n@map a b \"h\"")
        assertSound(triple, "triple")
        let heights = triple.arrows.map(\.start.y)
        XCTAssertEqual(heights, heights.sorted())
    }

    func testAMapPastAnotherObjectGoesAroundIt() throws {
        let laidOut = layout("@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@obj c 0 2 \"C\"\n@map a b \"f\"\n@map b c \"g\"\n@map a c \"gf\"")
        assertSound(laidOut, "composite")
        XCTAssertGreaterThan(laidOut["b"].gap(to: try laidOut.arrow("a", "c").middle), 3.6 * laidOut.scale)
    }

    func testLoopsLeaveAndReturnOnAFreeSide() throws {
        let laidOut = layout("@obj v 0 0 \"V\"\n@obj w 1 0 \"W\"\n@map v w \"f\"\n@map v v \"S\"\n@map v v \"T\"\n@map w w \"R\"")
        assertSound(laidOut, "loops")
        let (s, t, r) = (try laidOut.arrow("v", "v", "S"), try laidOut.arrow("v", "v", "T"), try laidOut.arrow("w", "w"))
        XCTAssertLessThan(s.middle.y, laidOut["v"].minY)
        XCTAssertGreaterThan(hypot(s.middle.x - t.middle.x, s.middle.y - t.middle.y), 22.4 * laidOut.scale)
        XCTAssertGreaterThan(r.middle.y, laidOut["w"].maxY)
    }

    // MARK: Crossings

    func testCrossingArrowsLeaveAGap() throws {
        let laidOut = layout(DiagramFixture.cube.diagram)
        for (over, under) in [(("a", "b"), ("b2", "d2")), (("a", "c"), ("c2", "d2"))] {
            let (front, back) = (try laidOut.arrow(over.0, over.1), try laidOut.arrow(under.0, under.1))
            XCTAssertTrue(front.cuts.isEmpty, "the near face is whole")
            XCTAssertEqual(back.cuts.map(\.over), [front.id])
            let ink = ArrowShape(back, scale: laidOut.scale).lines.flatMap(\.points)
            let nearest = ink.flatMap { point in front.samples.map { hypot($0.x - point.x, $0.y - point.y) } }.min()
            XCTAssertGreaterThan(try XCTUnwrap(nearest), 2.4 * laidOut.scale)
        }
    }

    func testTheNearFaceOfACubeIsInFrontWhateverTheOrder() throws {
        var random = DiagramRandom(seed: 3)
        let whole = DiagramFixture.cube.diagram
        for _ in 0 ..< 20 {
            let shuffled = whole.maps.shuffled(using: &random).reduce(MathBoard(objects: whole.objects)) {
                $0.applying(.map(from: $1.from, to: $1.to, latex: $1.latex))
            }
            let laidOut = layout(shuffled)
            XCTAssertTrue(try laidOut.arrow("a", "b").cuts.isEmpty)
            XCTAssertTrue(try laidOut.arrow("a", "c").cuts.isEmpty)
        }
    }

    // MARK: The connecting map

    func testTheSnakeTurnsBetweenTheRowsAndCrossesNoRow() throws {
        let laidOut = layout(DiagramFixture.snake.diagram)
        let snake = try laidOut.arrow("kc", "qa")
        XCTAssertEqual(snake.start.y, laidOut.axis("kc"), accuracy: 0.5)
        XCTAssertGreaterThan(snake.start.x, laidOut["kc"].maxX)
        XCTAssertLessThan(snake.end.x, laidOut["qa"].minX)
        XCTAssertGreaterThan(snake.middle.y, laidOut["b"].maxY)
        XCTAssertLessThan(snake.middle.y, laidOut["b2"].minY)
        XCTAssertEqual(laidOut.arrows.reduce(0) { $0 + $1.cuts.count }, 3, "only a, b and c cross it")
    }

    // MARK: Faces

    func testAFaceIsTheSameInAnyOrderOfItsCorners() throws {
        let square = DiagramFixture.square.diagram
        let areas = [["a", "b", "c", "d"], ["a", "b", "d", "c"], ["d", "a", "c", "b"]].map { ids -> CGFloat in
            let laidOut = layout(MathBoard(objects: square.objects, maps: square.maps).applying(.commute(ids: ids)))
            return abs(laidOut.faces.first?.outline.signedArea ?? 0)
        }
        XCTAssertGreaterThan(areas[0], 400)
        XCTAssertEqual(areas[0], areas[1], accuracy: 1)
        XCTAssertEqual(areas[0], areas[2], accuracy: 1)
        XCTAssertNotNil(layout(square).faces.first?.badge)
    }

    /// Two halves of a diagram that mirror each other have signs that do, too, even when a label is in the way in one of them.
    func testFacesThatMatchHaveMatchingSigns() throws {
        let pair = """
        @obj t 1 2 "T"
        @obj x 2 1 "X"
        @obj p 2 2 "XxY"
        @obj y 2 3 "Y"
        @map p x "p"
        @map p y "q"
        @map t x "f"
        @map t y "g"
        @map t p "abc" dashed
        @commute t x p
        @commute t y p
        """
        for laidOut in [layout(pair), layout(pair).settled(), DiagramLayout.layout(MathBoard(stream: pair), in: wide)] {
            let signs = try laidOut.faces.map { try XCTUnwrap($0.badge) }
            XCTAssertEqual(signs.count, 2)
            let axis = laidOut["t"].midX
            XCTAssertEqual(signs[0].center.y, signs[1].center.y, accuracy: 0.01)
            XCTAssertEqual(axis - signs[0].center.x, signs[1].center.x - axis, accuracy: 0.01)
            XCTAssertEqual(signs[0].radius, signs[1].radius)
            assertSound(laidOut, "a pair")
        }
    }

    func testAllUprightArrowsPassUnderTheSnake() throws {
        let laidOut = layout(DiagramFixture.snake.diagram)
        XCTAssertTrue(try laidOut.arrow("kc", "qa").cuts.isEmpty)
        for (from, to) in [("a", "a2"), ("b", "b2"), ("c", "c2")] { XCTAssertEqual(try laidOut.arrow(from, to).cuts.count, 1) }
    }

    func testLabelsKeepAwayFromACrossingWhenThereIsRoom() throws {
        let laidOut = layout(DiagramFixture.cube.diagram)
        let label = try XCTUnwrap(laidOut.arrow("a", "b").label).frame
        XCTAssertGreaterThan(try laidOut.arrow("b2", "d2").samples.map(label.gap(to:)).min() ?? 0, 7 * laidOut.scale)
    }

    func testAFaceWithUnknownOrTooFewCornersIsLeftOut() {
        let square = DiagramFixture.square.diagram
        XCTAssertEqual(layout(square.applying(.commute(ids: ["a", "nope", "b"]))).faces.count, 1)
        XCTAssertEqual(layout(square.applying(.commute(ids: ["a", "a", "a"]))).faces.count, 1)
    }

    // MARK: Streaming

    func testWhatIsDrawnStaysWhereItIsAsTheDiagramGrows() {
        for fixture in [DiagramFixture.square, .triangle, .exact, .cube, .parallel] {
            let moments = fixture.prefixes.map { layout($0) }
            for (now, next) in zip(moments, moments.dropFirst()) {
                for object in now.objects {
                    XCTAssertEqual(object.frame.midX, next[object.id].midX, accuracy: 0.01, "\(fixture.name) \(object.id)")
                    XCTAssertEqual(object.frame.midY, next[object.id].midY, accuracy: 0.01, "\(fixture.name) \(object.id)")
                }
            }
        }
    }

    func testLabelsKeepTheirSideAsTheDiagramGrows() {
        for fixture in DiagramFixture.all {
            let moments = fixture.prefixes.map { layout($0) }
            for (now, next) in zip(moments, moments.dropFirst()) {
                for arrow in now.arrows {
                    guard let label = arrow.label, let later = next.arrows.first(where: { $0.id == arrow.id }), let moved = later.label else { continue }
                    let (before, after) = (label.frame.midpoint - arrow.middle, moved.frame.midpoint - later.middle)
                    XCTAssertGreaterThan(before.x * after.x + before.y * after.y, 0, "\(fixture.name) \(arrow.id.latex) changes side")
                }
            }
        }
    }

    // MARK: Bounds, odd input, speed

    func testSettlingCentersAndGrows() {
        let laidOut = layout(DiagramFixture.square.diagram)
        let settled = laidOut.settled()
        XCTAssertGreaterThan(settled.scale, laidOut.scale)
        XCTAssertEqual(settled.contentBounds.midX, settled.size.width / 2, accuracy: 1)
        XCTAssertEqual(settled.settled().contentBounds.midX, settled.contentBounds.midX, accuracy: 0.5)
    }

    /// A window as narrow as a phone. Things move closer together before their labels get too small.
    func testTheSnakeStaysReadableInANarrowWindow() {
        let laidOut = DiagramLayout.layout(DiagramFixture.snake.diagram, in: CGSize(width: 380, height: 760))
        XCTAssertGreaterThanOrEqual(laidOut.settled().scale * LaidOutDiagram.labelSize, 12)
        assertSound(laidOut, "narrow snake")
    }

    func testOddInputNeverCrashes() {
        for size in [CGSize.zero, CGSize(width: -5, height: 30), CGSize(width: CGFloat.nan, height: 100), CGSize(width: 12, height: 9)] {
            for fixture in DiagramFixture.all { _ = layout(fixture.diagram, in: size).settled() }
        }
        for letter in [0, -4, CGFloat.nan, .infinity, 1e9] {
            let laidOut = DiagramLayout.layout(DiagramFixture.cube.diagram, in: wide, typesetter: BoxTypesetter(letter: letter, height: letter))
            XCTAssertTrue(laidOut.objects.allSatisfy { $0.frame.origin.x.isFinite && $0.frame.width.isFinite })
        }
        XCTAssertTrue(layout(MathBoard()).objects.isEmpty)
        XCTAssertEqual(layout(MathBoard(title: "Only a title")).title, "Only a title")
    }

    func testLayoutIsFast() throws {
        #if DEBUG
        throw XCTSkip("timed in release only")
        #else
        let diagram = MathBoard.dense(rows: 5, cols: 8)
        _ = layout(diagram)
        let clock = ContinuousClock()
        let times = (0 ..< 20).map { _ in clock.measure { _ = layout(diagram) } }.sorted()
        XCTAssertLessThan(times[10], .milliseconds(4), "\(diagram.objects.count) objects, \(diagram.maps.count) maps")
        #endif
    }
}

extension MathBoard {
    /// Up to 14 objects on a grid of at most 4 by 5, some with long labels, joined at random.
    static func random(using random: inout DiagramRandom) -> MathBoard {
        let (rows, cols) = (Int.random(in: 1 ... 4, using: &random), Int.random(in: 1 ... 5, using: &random))
        let cells = (0 ..< rows * cols).shuffled(using: &random).prefix(.random(in: 1 ... 14, using: &random))
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        func word(_ longest: Int) -> String {
            String((0 ..< Int.random(in: 1 ... longest, using: &random)).map { _ in letters.randomElement(using: &random) ?? "a" })
        }
        let start = cells.reduce(MathBoard()) { diagram, cell in
            diagram.applying(.obj(id: "\(cell)", row: cell / cols, col: cell % cols, latex: word(cell % 4 == 0 ? 8 : 2)))
        }
        let ids = start.objects.map(\.id)
        return (0 ..< Int.random(in: 0 ... ids.count * 3 / 2, using: &random)).reduce(start) { diagram, _ in
            guard let from = ids.randomElement(using: &random), let to = ids.randomElement(using: &random) else { return diagram }
            let bend = Int.random(in: 0 ... 7, using: &random) == 0 ? [-2, -1, 1, 2].randomElement(using: &random) ?? 1 : 0
            return diagram.applying(.map(
                from: from, to: to, latex: word(4), kind: MapKind.allCases.randomElement(using: &random) ?? .plain, bend: bend
            ))
        }
    }

    /// A full grid where every object maps to its right and lower neighbor.
    static func dense(rows: Int, cols: Int) -> MathBoard {
        let cells = (0 ..< rows).flatMap { row in (0 ..< cols).map { (row, $0) } }
        let objects = cells.reduce(MathBoard()) { $0.applying(.obj(id: "\($1.0).\($1.1)", row: $1.0, col: $1.1, latex: "X")) }
        return cells.reduce(objects) { diagram, cell in
            let (row, col) = cell
            let right = diagram.applying(.map(from: "\(row).\(col)", to: "\(row).\(col + 1)", latex: "f"))
            return right.applying(.map(from: "\(row).\(col)", to: "\(row + 1).\(col)", latex: "g"))
        }
    }
}
