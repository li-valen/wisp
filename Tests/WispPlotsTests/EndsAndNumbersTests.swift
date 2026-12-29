import WispCanvas
import XCTest
@testable import WispPlots
@testable import WispVisuals

/// Rings, long sums, and the numbers along the axes.
final class EndsAndNumbersTests: XCTestCase {
    // MARK: - Rings

    /// A ring says where a curve is heading. The cosine of 1/x is heading nowhere, although it is the same on both sides.
    func testARingOnlyMarksALimitThatIsThere() throws {
        for source in ["cos(1/x)", "sin(1/x)", "sin(1/x)^2", "2x*sin(1/x)-cos(1/x)"] {
            let scene = try stageScene("@board plot \"A\" -1..1 -1.2..1.2\n@put f \(source)")
            XCTAssertEqual(try scene.traced("f").rings.count, 0, source)
        }
        for (source, height) in [("sin(x)/x", 1.0), ("x*sin(1/x)", 0), ("(x^2-1)/(x-1)", 2), ("(1-cos(x))/x^2", 0.5)] {
            let scene = try stageScene("@board plot \"A\" -2..2 -1..3\n@put f \(source)"), rings = try scene.traced("f").rings
            XCTAssertEqual(rings.count, 1, source)
            XCTAssertEqual(scene.room.spot(rings[0]).y, height, accuracy: 0.02, source)
        }
    }

    /// The slope of |x| has two open ends, and nothing between them.
    func testASlopeThatJumpsIsOpenOnBothSides() throws {
        for source in ["abs(x)", "max(x,0)"] {
            let curve = try board("f \(source)", "g f'(x)").traced("g")
            XCTAssertEqual(curve.rings.count, 2, source)
            XCTAssertEqual(curve.stops.count, 0, source)
        }
        XCTAssertEqual(try board("f x^(1/3)").traced("f").pieces.count, 1, "the cube root is one curve")
        XCTAssertLessThan(try XCTUnwrap(try board("f x^(2/3)").traced("f").pieces.joined().map(\.x).min()), 60, "and a cusp has two sides")
    }

    func testAPieceThatADotDoesNotFillIsOpen() throws {
        let scene = try stageScene("@board plot \"Step\" -2..3 -1..3\n@put f 1 -2..1\n@put g 2 1..3\n@put P 1,2"), reel = scene.reel
        let ends = OpenEnds(reel)
        guard case let .graph(low)? = reel.still.figure("f")?.form, case let .graph(high)? = reel.still.figure("g")?.form else { return XCTFail("no curves") }
        XCTAssertEqual(ends.of("f", low), [Spot(1, 1)])
        XCTAssertEqual(ends.of("g", high), [])
        // A dot that runs along another curve says nothing about this one.
        let area = OpenEnds(try stageScene("@board plot \"Area\" -2..3 -1..3\n@put b 1\n@put f x 0..b\n@put F x^2/2 0..b\n@put P b,b^2/2").reel)
        XCTAssertEqual(area.of("f", low), [])
    }

    /// A faint dot is an end that does not belong to its curve.
    func testAFaintDotIsHollow() throws {
        let scene = try board("P 1,1 faint", "Q 2,1")
        XCTAssertEqual(scene.ink("P").first?.color, scene.brush.theme.paper)
        XCTAssertEqual(scene.ink("P").count, 2)
        XCTAssertTrue(scene.ink("P").flatMap(\.dots).isEmpty && !scene.ink("Q").flatMap(\.dots).isEmpty)
    }

    // MARK: - Many

    /// The bars that are drawn, the number of them and their sum are about the same thing.
    func testTwoHundredBarsAreTwoHundred() throws {
        let scene = try stageScene("@board plot \"Many\" 0..2 0..4\n@put f x^2\n@put n 200 \"n\"\n@put b bars f 0..2 n left\n@put s sum(k,0,n-1,(2k/n)^2*2/n) \"sum\"")
        guard case let .bars(bars)? = scene.reel.still.figure("b")?.form, case let .number(sum)? = scene.reel.still.figure("s")?.form else { return XCTFail("no bars") }
        XCTAssertEqual(bars.count, 200)
        XCTAssertEqual(bars.reduce(0) { $0 + ($1.to - $1.from) * $1.height }, sum, accuracy: 1e-9)
        XCTAssertLessThan(scene.ink("b").count, 5, "one area with a fine edge")
        let row = try stageScene("@board plot \"Harmonic\" 0..200 0..7\n@put s sum(k,1,n,1/k) 1..200")
        XCTAssertEqual(row.ink("s").flatMap(\.dots).count, 200)
    }

    // MARK: - The axes

    /// The unit circle runs through 1 and -1 on both axes. Its line stays whole, and the numbers make way.
    func testACurveRunsThroughNoNumber() throws {
        for things in ["c circle 0,0 1", "c cos(t),sin(t) 0..2pi", "c x^2+y^2=1"] {
            let scene = try stageScene("@board plot \"Circle\" -1.6..1.6 -1.3..1.3\n@put \(things) lilac\n@put r 1 \"r\"")
            let numbers = scene.still.first { $0.id == "@numbers" }?.marks ?? [], course = scene.ink("c").flatMap(\.course)
            XCTAssertGreaterThan(numbers.count, 6, things)
            for number in numbers { XCTAssertFalse(course.contains(where: number.bounds.insetBy(dx: 3, dy: 5).contains), things) }
            XCTAssertEqual(scene.still.first { $0.id == "@halos" }?.marks.count, 0, things)
        }
    }

    /// Far from zero, the numbers of one axis are still where they belong, although the other axis has its zero a million steps away.
    func testNumbersStandAtTheirPlacesFarFromZero() throws {
        let scene = try stageScene("@board plot \"Far\" 90..110 1000000..1000008\n@put f 1000002+abs(x-100)")
        let ground = PlotGround(scene.brush).marks.filter(\.isWords).map(\.bounds)
        let across = ground.filter { $0.minY > scene.room.area.maxY - 30 }.map(\.midX).sorted()
        XCTAssertGreaterThanOrEqual(across.count, 3)
        for (left, right) in zip(across, across.dropFirst()) { XCTAssertGreaterThan(right - left, 40) }
    }

    /// Both strips of an epsilon and a delta have a line on every side that is not at the edge of the paper.
    func testALevelAreaHasItsEdges() throws {
        let scene = try stageScene("@board plot \"Strips\" 0..4 0..8\n@put E area 3 5 0..4\n@put D area 0 8 1..2\n@put F area x^2 0..2")
        XCTAssertEqual(scene.ink("E").count, 3, "a wash, above and below")
        XCTAssertEqual(scene.ink("D").count, 3, "a wash, left and right")
        XCTAssertEqual(scene.ink("F").count, 2, "a wash and its right side: the curve and the axis are lines already")
    }
}
