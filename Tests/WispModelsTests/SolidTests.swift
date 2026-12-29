import XCTest
import simd
@testable import WispModels

/// Whatever is drawn has to be closed, face outward and have the edges that a hand would draw.
final class SolidTests: XCTestCase {
    private static let solids: [(name: String, solid: Solid, edges: Int, volume: Float?)] = [
        ("box", .box(.zero, Place(2, 2, 2)), 12, 8),
        ("rod", .rod(Place(0, -1, 0), Place(0, 1, 0), radius: 1), 2, 2 * .pi),
        ("cone", .cone(.zero, Place(3, 0, 0), radius: 1), 1, .pi),
        ("ball", .ball(.zero, radius: 1), 0, 4 / 3 * .pi),
        ("ring", .ring(.zero, along: Place(0, 1, 0), radius: 2, thickness: 0.5), 0, 2 * .pi * .pi * 2 * 0.25),
        ("plate", .plate([SIMD2(0, 0), SIMD2(4, 0), SIMD2(4, 4), SIMD2(0, 4)], holes: [[SIMD2(1, 1), SIMD2(1, 2), SIMD2(2, 2), SIMD2(2, 1)]], thickness: 1), 24, 15),
        ("half a pipe", .turned([SIMD2(1, 0), SIMD2(2, 0), SIMD2(2, 1), SIMD2(1, 1)], isClosed: true, arc: 0 ... 180), 12, 1.5 * .pi),
        ("wire", .tube([.zero, Place(2, 0, 0), Place(4, 0, 0)], radius: 0.5), 2, .pi),
        ("spring", .spring(.zero, Place(0, 2, 0), radius: 0.5, wire: 0.1, turns: 4), 2, nil),
        ("block", .block([SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(2, 1), SIMD2(2, 0), SIMD2(3, 0), SIMD2(3, 2), SIMD2(0, 2)], backed: [SIMD2(0, 0), SIMD2(3, 0), SIMD2(3, 2), SIMD2(0, 2)], depth: 1, thickness: 2), 24, nil),
    ]

    /// The size of what its faces go around. It is negative for a solid that is inside out, and too small for one with a wrong face.
    private func volume(_ mesh: Mesh) -> Float {
        mesh.faces.reduce(0) { sum, face in
            let (a, b, c) = (mesh.corners[Int(face.x)].place, mesh.corners[Int(face.y)].place, mesh.corners[Int(face.z)].place)
            return sum + simd_dot(a, simd_cross(b, c)) / 6
        }
    }

    func testEachIsAsLargeAsItShouldBeAndFacesOutward() {
        for (name, solid, _, right) in Self.solids {
            let size = volume(solid.mesh)
            if let right { XCTAssertEqual(size, right, accuracy: abs(right) * 0.04, name) } else { XCTAssertGreaterThan(size, 0, name) }
        }
    }

    func testNormalsLookTheSameWayAsTheirFaces() {
        for (name, solid, _, _) in Self.solids {
            let mesh = solid.mesh
            for face in mesh.faces {
                let corners = (0 ..< 3).map { mesh.corners[Int(face[$0])] }
                let way = simd_cross(corners[1].place - corners[0].place, corners[2].place - corners[0].place)
                guard simd_length(way) > 1e-6 else { continue }
                for corner in corners {
                    XCTAssertEqual(simd_length(corner.normal), 1, accuracy: 1e-3, name)
                    XCTAssertGreaterThan(simd_dot(simd_normalize(way), corner.normal), 0.7, name)
                }
            }
        }
    }

    func testOnlyRealEdgesAreDrawn() {
        for (name, solid, edges, _) in Self.solids { XCTAssertEqual(solid.mesh.creases.count, edges, name) }
    }

    func testAShapeWithHolesIsFilledAndTheHolesAreNot() {
        let outline = Solid.circle(5), holes = [Solid.circle(1, around: SIMD2(2.5, 0)), Solid.circle(1, around: SIMD2(-2, 1)), Solid.circle(0.5, around: SIMD2(0, -3))].map { Array($0.reversed()) }
        let points = outline + holes.flatMap { $0 }
        let filled = Triangulation.triangles(outline, holes: holes).reduce(Float(0)) { sum, face in
            let area = Triangulation.area([points[Int(face.x)], points[Int(face.y)], points[Int(face.z)]])
            XCTAssertGreaterThanOrEqual(area, 0)
            return sum + area
        }
        let right = Triangulation.area(outline) + holes.reduce(0) { $0 + Triangulation.area($1) }
        XCTAssertEqual(filled, right, accuracy: right * 0.001)
    }

    // MARK: - Where a form turns away

    func testABallHasOneRoundOutline() {
        let lines = Contours(Solid.ball(.zero, radius: 1).mesh).lines(from: Place(2, 3, 12))
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines.allSatisfy(\.isClosed))
        for point in lines[0].points { XCTAssertEqual(simd_length(point), 1, accuracy: 0.01) }
    }

    func testARodHasTwoSidesAndABoxNone() {
        let sides = Contours(Solid.rod(Place(0, -1, 0), Place(0, 1, 0), radius: 0.5).mesh).lines(from: Place(0, 0, 10))
        XCTAssertEqual(sides.count, 2)
        for side in sides { XCTAssertEqual(abs(side.points[0].x), 0.5, accuracy: 0.03) }
        XCTAssertEqual(Contours(Solid.box(.zero, Place(1, 1, 1)).mesh).lines(from: Place(3, 4, 10)).count, 0)
    }
}
