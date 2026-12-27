import CoreGraphics
import SwiftUI
import WispMath
import XCTest
@testable import WispCanvas

/// What the pen makes of a diagram.
final class DiagramInkTests: XCTestCase {
    private let size = CGSize(width: 640, height: 400)

    private func layout(_ diagram: MathBoard) -> LaidOutDiagram {
        DiagramLayout.layout(diagram, in: size, typesetter: BoxTypesetter())
    }

    private func arrow(_ kind: MapKind) throws -> (LaidOutDiagram.Arrow, CGFloat) {
        let laidOut = layout(MathBoard(stream: "@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map a b \"f\" \(kind.rawValue)"))
        return (try laidOut.arrow("a", "b"), laidOut.scale)
    }

    // MARK: Heads and tails

    func testEachKindHasItsOwnHeadsAndTails() throws {
        for kind in MapKind.allCases {
            let (arrow, scale) = try arrow(kind)
            let shape = ArrowShape(arrow, scale: scale)
            XCTAssertEqual(shape.heads.count, kind == .epi ? 2 : kind == .equal ? 0 : 1, "\(kind)")
            XCTAssertEqual(shape.tail.isEmpty, kind != .mono, "\(kind)")
            XCTAssertEqual(arrow.tilde != nil, kind == .iso, "\(kind)")
            switch kind {
            case .equal: XCTAssertEqual(shape.lines.count, 2)
            case .dashed: XCTAssertGreaterThan(shape.lines.count, 3)
            default: XCTAssertEqual(shape.lines.count, 1)
            }
        }
    }

    func testTheHeadEndsExactlyAtTheTipAndPointsAlongTheArrow() throws {
        for kind in MapKind.allCases where kind != .equal {
            let (arrow, scale) = try arrow(kind)
            let head = try XCTUnwrap(ArrowShape(arrow, scale: scale).heads.first)
            XCTAssertEqual(head.tip.x, arrow.end.x, accuracy: 0.01)
            XCTAssertEqual(head.tip.y, arrow.end.y, accuracy: 0.01)
            XCTAssertLessThan(head.back.x, head.tip.x)
        }
    }

    func testAMonoTailOpensBackwardsAndDashesStartAndEndWhole() throws {
        let (mono, scale) = try arrow(.mono)
        let barbs = ArrowShape(mono, scale: scale).tail
        XCTAssertEqual(barbs.count, 3)
        XCTAssertGreaterThan(barbs[1].x, barbs[0].x)
        XCTAssertGreaterThan(barbs[1].x, barbs[2].x)
        let (dashed, zoom) = try arrow(.dashed)
        let lines = ArrowShape(dashed, scale: zoom).lines.map(\.points)
        let lengths = lines.map { hypot($0[$0.count - 1].x - $0[0].x, $0[$0.count - 1].y - $0[0].y) }
        XCTAssertEqual(try XCTUnwrap(lengths.min()), try XCTUnwrap(lengths.max()), accuracy: 0.1)
        XCTAssertEqual(lines[0][0].x, dashed.start.x, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(lines.last?.last).x, dashed.end.x, accuracy: 0.01)
    }

    func testTheLineIsDrawnFromItsTailToItsTip() throws {
        for kind in MapKind.allCases {
            let (arrow, scale) = try arrow(kind)
            let windows = ArrowShape(arrow, scale: scale).lines.map(\.window)
            XCTAssertEqual(windows.map(\.lowerBound), windows.map(\.lowerBound).sorted(), "\(kind)")
            XCTAssertEqual(try XCTUnwrap(windows.last).upperBound, 1, accuracy: 0.001, "\(kind)")
        }
    }

    // MARK: Ink

    /// The pen strays a little, and it must not stray into a label.
    func testNoArrowLeavesInkOnAnyLabel() throws {
        for fixture in DiagramFixture.all {
            let laidOut = layout(MathBoard(objects: fixture.diagram.objects, maps: fixture.diagram.maps)).settled()
            let strokes = laidOut.elements(.light).flatMap(\.parts).compactMap { part -> CGPath? in
                guard case let .stroke(_, path, _, _) = part else { return nil }
                return path
            }
            XCTAssertGreaterThanOrEqual(strokes.count, laidOut.arrows.count, fixture.name)
            for frame in laidOut.objects.map(\.frame) + laidOut.arrows.compactMap(\.label?.frame) {
                let touched = strokes.filter { $0.boundingBoxOfPath.intersects(frame) && !$0.intersection(CGPath(rect: frame, transform: nil)).isEmpty }
                XCTAssertTrue(touched.isEmpty, "\(fixture.name) \(frame)")
            }
        }
    }

    func testEveryPartOfADiagramHasAKeyOfItsOwn() {
        for fixture in DiagramFixture.all {
            let keys = layout(fixture.diagram).elements(.light).map(\.key)
            XCTAssertEqual(Set(keys).count, keys.count, fixture.name)
        }
    }

    /// The ring has to fit between the object and the tips of its arrows.
    func testTheRingAroundAnObjectTouchesNoArrow() throws {
        for fixture in DiagramFixture.all {
            for object in fixture.diagram.objects {
                let laidOut = layout(fixture.diagram.focusing(object.id)).settled()
                let elements = laidOut.elements(.light)
                let ring = try XCTUnwrap(elements.first { $0.key == .focusRing(object.id) }, fixture.name)
                guard case let .stroke(_, path, _, _)? = ring.parts.first else { return XCTFail("no ring") }
                let shafts = laidOut.arrows.flatMap { ArrowShape($0, scale: laidOut.scale).lines }.flatMap(\.points)
                let box = path.boundingBoxOfPath
                XCTAssertTrue(shafts.allSatisfy { !box.contains($0) || !path.contains($0) }, "\(fixture.name) \(object.id)")
            }
        }
    }

    func testWhatTheVoiceIsOnIsCoralAndWhatMustExistIsToo() throws {
        let laidOut = layout(DiagramFixture.triangle.diagram.focusing("g"))
        for theme in [CanvasTheme.light, .dark] {
            let elements = laidOut.elements(theme)
            XCTAssertTrue(elements.contains { $0.key == .focusWash("g") })
            let coral = elements.filter { $0.parts.contains { if case let .stroke(_, _, color, _) = $0 { color == theme.accent } else { false } } }
            XCTAssertEqual(coral.count, 2, "the ring and the dashed map")
        }
        XCTAssertFalse(layout(DiagramFixture.triangle.diagram.focusing("nope")).elements(.light).contains { $0.key == .focusRing("nope") })
    }

    // MARK: Words

    func testVoiceOverHearsTheMaps() {
        XCTAssertEqual(
            layout(DiagramFixture.triangle.diagram).spokenSummary,
            "Kill the kernel first. φ from G to H. π from G to G/K, onto. φ\u{304} from G/K to H, which has to exist. G, H, G/K commutes"
        )
    }
}
