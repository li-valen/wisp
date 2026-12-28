import simd
import WispVisuals
import XCTest
@testable import WispLinear

final class SpaceTests: XCTestCase {
    private func map(_ rows: [Double]) -> SpaceMap { SpaceMap(rows: [[rows[0], rows[1], rows[2]], [rows[3], rows[4], rows[5]], [rows[6], rows[7], rows[8]]]) }

    private var maps: [SpaceMap] {
        var random = SeededRandom(seed: 11)
        return (0 ..< 300).map { _ in map((0 ..< 9).map { _ in .random(in: -2 ... 2, using: &random) }) }
            + [map([1, 0, 0, 0, 1, 0, 0, 0, 0]), map([0, 0, 1, 1, 0, 0, 0, 1, 0]), map([-1, 0, 0, 0, -1, 0, 0, 0, 1]), map([0, -1, 0, 1, 0, 0, 0, 0, 0]), map([-1, 0, 0, 0, -1, 0, 0, 0, -1])]
    }

    func testTheWayStartsAtNothingAndEndsAtTheMap() {
        for item in maps {
            let way = SpaceWay(item)
            XCTAssertLessThan(way.map(at: 0).distance(to: .identity), 1e-9)
            XCTAssertLessThan(way.map(at: 1).distance(to: item), 1e-9)
            for step in 0 ..< 50 {
                let gap = way.map(at: Double(step) / 50).distance(to: way.map(at: Double(step + 1) / 50))
                XCTAssertLessThan(gap, 0.35, "\(item) jumps")
            }
        }
    }

    /// A turn of space looks like one, and nothing gets smaller on the way.
    func testATurnTurns() {
        for rows in [[0, 0, 1, 1, 0, 0, 0, 1, 0], [0, -1, 0, 1, 0, 0, 0, 0, 1], [-1, 0, 0, 0, -1, 0, 0, 0, 1]] as [[Double]] {
            let way = SpaceWay(map(rows))
            for part in stride(from: 0.0, through: 1, by: 0.1) {
                XCTAssertEqual(simd_length(way.map(at: part)(SIMD3(1, 2, 3))), simd_length(SIMD3<Double>(1, 2, 3)), accuracy: 1e-9)
            }
        }
    }

    func testFindsTheLineThatATurnTurnsAround() throws {
        for (rows, line) in [([0, 0, 1, 1, 0, 0, 0, 1, 0], Place3(1, 1, 1)), ([-1, 0, 0, 0, -1, 0, 0, 0, 1], Place3(0, 0, 1)), ([0, -2, 0, 2, 0, 0, 0, 0, 3], Place3(0, 0, 1))] as [([Double], Place3)] {
            let found = try XCTUnwrap(map(rows).turnedAround)
            XCTAssertLessThan(simd_length(simd_cross(found, line)), 1e-7)
        }
        for item in maps { if let line = item.turnedAround { XCTAssertLessThan(simd_length(simd_cross(item(line), line)), 1e-6 * max(1, item.size)) } }
        XCTAssertNil(map([1, 1, 0, 0, 1, 0, 0, 0, 1]).turnedAround)
    }

    /// The floor moves as the plane does under the same matrix.
    func testMovesTheFloorByTheLawOfThePlane() {
        var random = SeededRandom(seed: 4)
        for _ in 0 ..< 200 {
            let (a, b, c, d) = (Double.random(in: -2 ... 2, using: &random), Double.random(in: -2 ... 2, using: &random), Double.random(in: -2 ... 2, using: &random), Double.random(in: -2 ... 2, using: &random))
            let flat = LinearMap(a, b, c, d)
            let way = SpaceWay(map([a, b, 0, c, d, 0, 0, 0, 1]))
            for part in [0.3, 0.7] {
                let (mine, theirs) = (way.map(at: part)(SIMD3(1, 2, 0)), flat.part(part)(Spot(1, 2)))
                XCTAssertEqual(mine.x, theirs.x, accuracy: 1e-6, "\(flat)")
                XCTAssertEqual(mine.y, theirs.y, accuracy: 1e-6, "\(flat)")
                XCTAssertEqual(mine.z, 0, accuracy: 1e-6)
            }
        }
    }

    /// Seen from its tip, a vector looks short, and a turn that keeps its length looks like growing.
    func testNoVectorIsSeenFromItsTip() throws {
        for word in ["space:[0,-1,0;1,0,0;0,0,1]v(1,1,1)", "space:u(1,1,1)", "space:v(2,1,1)w(1,1,1)", "space:[1,0,0;0,1,0;0,0,0]b(1,2,2)"] {
            let space = try XCTUnwrap(SpaceWord(word)), drawing = SpaceDrawing(space, in: CGSize(width: 580, height: 360))
            let camera = drawing.camera(around: .zero, turn: 0)
            for vector in drawing.vectors {
                let far = hypot(camera.point(vector.tip).x - camera.point(.zero).x, camera.point(vector.tip).y - camera.point(.zero).y)
                XCTAssertGreaterThan(Double(far) / (camera.scale * simd_length(vector.tip)), 0.5, word)
            }
        }
    }

    /// A square corner stands where the closest point is, and nowhere else.
    func testOnlyAStraightProjectionHasASquareCorner() throws {
        func drawing(_ word: String) throws -> SpaceDrawing { SpaceDrawing(try XCTUnwrap(SpaceWord(word)), in: CGSize(width: 580, height: 360)) }
        let straight = try drawing("space:[2/3,-1/3,-1/3;-1/3,2/3,-1/3;-1/3,-1/3,2/3]b(0,1,2)")
        XCTAssertTrue(straight.isShadow && straight.isStraight)
        let slanted = try drawing("space:[1,0,1;0,1,0;0,0,0]b(1,2,2)")
        XCTAssertTrue(slanted.isShadow && !slanted.isStraight)
        for word in ["space:[1,0,0;0,1,0;0,0,0]", "space:[1,1,0;0,1,0;0,0,0]b(1,2,2)", "space:[1,0,0;0,1,0;0,0,1]b(1,2,2)"] { XCTAssertFalse(try drawing(word).isShadow, word) }
        XCTAssertTrue(try drawing("space:[0,-1,0;1,0,0;0,0,1]v(1,1,1)").labels.contains { $0.host != .axis(.zero) && $0.tone == .line }, "the line in the middle of a turn has a name")
    }

    func testFindsWhatIsLostAndWhatIsLeft() {
        let cases: [([Double], kernel: Int, image: Int)] = [
            ([1, 0, 0, 0, 1, 0, 0, 0, 0], 1, 2), ([1, 1, 1, 1, 1, 1, 1, 1, 1], 2, 1), ([1, 2, 3, 4, 5, 6, 7, 8, 9], 1, 2), ([0, 0, 0, 0, 0, 0, 0, 0, 0], 3, 0), ([2, 0, 0, 0, 1, 1, 0, 0, 1], 0, 3),
            ([1.0 / 3, 1.0 / 3, 1.0 / 3, 1.0 / 3, 1.0 / 3, 1.0 / 3, 1.0 / 3, 1.0 / 3, 1.0 / 3], 2, 1),
        ]
        for (rows, kernel, image) in cases {
            let item = map(rows)
            XCTAssertEqual(item.kernel.count, kernel, "\(rows)")
            XCTAssertEqual(item.image.count, image, "\(rows)")
            for way in item.kernel { XCTAssertLessThan(simd_length(item(way)), 1e-9) }
        }
    }

    func testReadsAWord() throws {
        let word = try XCTUnwrap(SpaceWord("space:[1,0,0;0,1/2,0;0,0,-1]b(1,2,2)(0,1,0)"))
        XCTAssertEqual(word.map?(SIMD3(1, 1, 1)), SIMD3(1, 0.5, -1))
        XCTAssertEqual(word.vectors.map(\.name), ["b", ""])
        XCTAssertEqual(word.vectors.map(\.tip), [SIMD3(1, 2, 2), SIMD3(0, 1, 0)])
        XCTAssertEqual(SpaceWord("space:u(1,0,1)v(0,1,1)span(u,v)")?.spans, [[0, 1]])
        XCTAssertEqual(SpaceWord("space:u(1,0,1)v(0,1,1)n(-1,-1,1)span(u,v)")?.spans, [[0, 1]])
        // Two rows are a map onto the floor.
        XCTAssertEqual(SpaceWord("space[1,0,1;0,1,1]")?.map?(SIMD3(1, 1, 1)), SIMD3(2, 2, 0))
        for wrong in ["space", "space:", "spaceship", "space:[1,2;3,4]", "space:(1,2)", "space:u(1,2,x)", "space:u(1,2,3", "space:u(1,2,3)span(w)", "space:[1,0,0;0,1,0;0,0,1", "space:[1e9,0,0;0,1,0;0,0,1]"] {
            XCTAssertNil(SpaceWord(wrong), wrong)
        }
    }
}
