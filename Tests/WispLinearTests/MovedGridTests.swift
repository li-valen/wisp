import CoreGraphics
import WispCanvas
import WispVisuals
import XCTest
@testable import WispLinear

final class MovedGridTests: XCTestCase {
    private let room = StageRoom(Stage(kind: .grid), view: StageView(x: -2 ... 5, y: -1 ... 3), paper: StageRoom.paper(for: .grid))

    /// The part of a line between its ends that lies on the paper, or nil.
    private func isSeen(_ line: MovedGrid.Line, _ map: LinearMap) -> Bool {
        !room.visible([room.point(map(line.from)), room.point(map(line.to))]).isEmpty
    }

    private func grid(_ map: LinearMap) -> MovedGrid { MovedGrid(map, in: room) }

    /// A map that is not flat takes the plane onto all of the plane, so no corner of the paper may stay bare.
    func testTheSquaresReachEveryCornerUnderAnyMatrix() {
        var random = SeededRandom(seed: 5)
        let some = (0 ..< 300).map { _ in
            LinearMap(.random(in: -3 ... 3, using: &random), .random(in: -3 ... 3, using: &random), .random(in: -3 ... 3, using: &random), .random(in: -3 ... 3, using: &random))
        }.filter { abs($0.determinant) > 0.5 }
        XCTAssertGreaterThan(some.count, 200)
        for map in some + [.identity, LinearMap(1, 4, 0, 1), LinearMap(0.2, 0, 0, 5)] {
            for isUpright in [true, false] {
                let lines = grid(map).lines.filter { $0.isUpright == isUpright }
                for corner in [CGPoint(x: room.reach.minX, y: room.reach.minY), CGPoint(x: room.reach.maxX, y: room.reach.minY), CGPoint(x: room.reach.minX, y: room.reach.maxY), CGPoint(x: room.reach.maxX, y: room.reach.maxY)] {
                    let spot = room.spot(corner)
                    // Where the corner came from.
                    let source = Spot(map.d * spot.x - map.b * spot.y, map.a * spot.y - map.c * spot.x) / map.determinant
                    let place = isUpright ? source.x : source.y
                    XCTAssertTrue(lines.contains { Double($0.offset) >= place - 1e-9 } || lines.contains { Double($0.offset) > place - 10 }, "\(map)")
                    let along = isUpright ? source.y : source.x
                    XCTAssertTrue(lines.allSatisfy { (isUpright ? $0.from.y : $0.from.x) <= along && along <= (isUpright ? $0.to.y : $0.to.x) }, "\(map)")
                }
            }
        }
    }

    /// Closer together they would be a gray smear, and would cost more than a frame has.
    func testLinesNeverSmear() {
        for part in stride(from: 0.0, through: 1, by: 0.01) {
            for end in [LinearMap(0.5, 0.5, 0.5, 0.5), LinearMap(0, 0, 0, 0), LinearMap(1, 2, 0.5, 1.02), LinearMap(30, 0, 0, 0.1)] {
                let map = end.part(part)
                let seen = grid(map).lines.filter { isSeen($0, map) }
                XCTAssertLessThan(seen.reduce(0) { $0 + $1.thickness }, 170, "\(end) at \(part)")
            }
        }
    }

    /// At 60 frames a second no line in sight comes or goes in one of them. One may come in at a corner of the paper, and at the very end the
    /// last of them are pressed onto the line.
    func testLinesComeAndGoGently() {
        let frames = Int(PlaneMotion.duration * 60)
        let end = LinearMap(0.5, 0.5, 0.5, 0.5)
        func lines(_ part: Double) -> [String: (thickness: CGFloat, length: CGFloat)] {
            let map = end.part(part)
            return Dictionary(uniqueKeysWithValues: grid(map).lines.map { line in
                let seen = room.visible([room.point(map(line.from)), room.point(map(line.to))]).first
                return ("\(line.isUpright)\(line.offset)", (line.thickness, seen.map { hypot($0[1].x - $0[0].x, $0[1].y - $0[0].y) } ?? 0))
            })
        }
        for step in 0 ..< frames - 4 {
            let (now, next) = (lines(Ease.smooth(Double(step) / Double(frames))), lines(Ease.smooth(Double(step + 1) / Double(frames))))
            for key in Set(now.keys).union(next.keys) {
                if let a = now[key], let b = next[key] { XCTAssertEqual(a.thickness, b.thickness, accuracy: 0.6, "\(key) at \(step)"); continue }
                let only = now[key] ?? next[key]
                XCTAssertLessThan(min((only?.length ?? 0) / 130, (only?.thickness ?? 0) / 0.6), 1, "\(key) at \(step): \(String(describing: only))")
            }
        }
    }

    func testAFlatMapLeavesItsAxesOnly() {
        XCTAssertEqual(Set(grid(LinearMap(0.5, 0.5, 0.5, 0.5)).lines.map(\.offset)), [0])
        XCTAssertTrue(grid(LinearMap(0, 0, 0, 0)).lines.allSatisfy { $0.offset == 0 })
    }

    /// The same lines at every moment, or the hand of the pen would slide along them.
    func testALineKeepsItsEnds() {
        let first = grid(LinearMap(1, 1, 0, 1).part(0.2)).lines.first { $0.offset == 1 && $0.isUpright }
        let later = grid(LinearMap(1, 1, 0, 1).part(0.7)).lines.first { $0.offset == 1 && $0.isUpright }
        XCTAssertNotNil(first)
        XCTAssertEqual(first?.from, later?.from)
        XCTAssertEqual(first?.to, later?.to)
    }
}
