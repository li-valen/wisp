import CoreGraphics
import DiagramFixtures
import SwiftUI
import XCTest
@testable import WispDiagram

final class DrawingTests: XCTestCase {
    private let size = CGSize(width: 960, height: 600)

    private func arrow(_ kind: MapKind) throws -> (LaidOutDiagram.Arrow, CGFloat) {
        let stream = "@obj a 0 0 \"A\"\n@obj b 0 1 \"B\"\n@map a b \"f\" \(kind.rawValue)"
        let laidOut = DiagramLayout.layout(LineReader.diagram(stream), in: size, typesetter: BoxTypesetter())
        return (try laidOut.arrow("a", "b"), laidOut.scale)
    }

    // MARK: Heads and tails

    func testEachKindHasItsOwnHeadsAndTails() throws {
        for kind in MapKind.allCases {
            let (arrow, scale) = try arrow(kind)
            let shape = ArrowShape(arrow, scale: scale, tip: 1)
            XCTAssertEqual(shape.heads.count, kind == .epi ? 2 : kind == .equal ? 0 : 1, "\(kind)")
            XCTAssertEqual(shape.tail.isEmpty, kind != .mono, "\(kind)")
            XCTAssertEqual(arrow.tilde != nil, kind == .iso, "\(kind)")
            switch kind {
            case .equal: XCTAssertEqual(shape.strokes.count, 2)
            case .dashed: XCTAssertGreaterThan(shape.strokes.count, 3)
            default: XCTAssertEqual(shape.strokes.count, 1)
            }
        }
    }

    func testTheHeadEndsExactlyAtTheTipAndPointsAlongTheArrow() throws {
        for kind in MapKind.allCases where kind != .equal {
            let (arrow, scale) = try arrow(kind)
            let head = try XCTUnwrap(ArrowShape(arrow, scale: scale, tip: 1).heads.first)
            XCTAssertEqual(head.tip.x, arrow.end.x, accuracy: 0.01)
            XCTAssertEqual(head.tip.y, arrow.end.y, accuracy: 0.01)
            XCTAssertLessThan(head.back.x, head.tip.x)
        }
    }

    func testAMonoTailOpensBackwardsAndDashesStartAndEndWhole() throws {
        let (mono, scale) = try arrow(.mono)
        let barbs = ArrowShape(mono, scale: scale, tip: 1).tail
        XCTAssertEqual(barbs.count, 3)
        XCTAssertGreaterThan(barbs[1].x, barbs[0].x)
        XCTAssertGreaterThan(barbs[1].x, barbs[2].x)
        let (dashed, zoom) = try arrow(.dashed)
        let shape = ArrowShape(dashed, scale: zoom, tip: 1)
        let lengths = shape.strokes.map { hypot($0[$0.count - 1].x - $0[0].x, $0[$0.count - 1].y - $0[0].y) }
        XCTAssertEqual(try XCTUnwrap(lengths.min()), try XCTUnwrap(lengths.max()), accuracy: 0.1)
        XCTAssertEqual(shape.strokes[0][0].x, dashed.start.x, accuracy: 0.01)
    }

    func testAnArrowDrawsOnFromItsTail() throws {
        for kind in MapKind.allCases {
            let (arrow, scale) = try arrow(kind)
            XCTAssertTrue(ArrowShape(arrow, scale: scale, tip: 0).isEmpty, "\(kind)")
            let half = ArrowShape(arrow, scale: scale, tip: 0.5)
            XCTAssertFalse(half.isEmpty)
            let furthest = half.strokes.flatMap { $0 }.map(\.x) + half.heads.map(\.tip.x)
            XCTAssertLessThanOrEqual(try XCTUnwrap(furthest.max()), arrow.middle.x + 1, "\(kind)")
        }
    }

    // MARK: Pixels

    /// Paints the arrows with labels that draw nothing, then looks for ink where the labels go.
    func testNoArrowLeavesInkOnAnyLabel() throws {
        for fixture in DiagramFixture.all {
            let plain = Diagram(objects: fixture.diagram.objects, maps: fixture.diagram.maps)
            let laidOut = DiagramLayout.layout(plain, in: size, typesetter: BoxTypesetter()).settled()
            let picture = try Picture(.still(laidOut), laidOut.size)
            for frame in laidOut.objects.map(\.frame) + laidOut.arrows.compactMap(\.label?.frame) {
                XCTAssertEqual(picture.inkCount(in: frame), 0, "\(fixture.name) \(frame)")
            }
            for arrow in laidOut.arrows where arrow.id.from != arrow.id.to && arrow.kind != .equal {
                let back = arrow.route.points(from: 0, to: arrow.route.length - 9 * laidOut.scale).last ?? .zero
                XCTAssertGreaterThan(picture.inkCount(in: CGRect(x: back.x - 1, y: back.y - 1, width: 2, height: 2)), 0, "\(fixture.name)")
            }
        }
    }

    /// With Reduce Motion the whole arrow fades in where it is. Otherwise it grows from its tail at full strength.
    func testReduceMotionFadesInsteadOfDrawingOn() throws {
        let laidOut = DiagramLayout.layout(DiagramFixture.square.diagram, in: size, typesetter: BoxTypesetter())
        let arrow = try laidOut.arrow("a", "b")
        let entering = Dictionary(uniqueKeysWithValues: laidOut.parts.map { ($0, 0.2) })
        func picture(isReduced: Bool) throws -> Picture {
            let scene = DiagramScene.still(laidOut, DiagramProgress(entering: entering))
            return try Picture(DiagramScene(board: scene.board, progress: scene.progress, focus: scene.focus, isReduced: isReduced), laidOut.size)
        }
        let (faded, drawn) = (try picture(isReduced: true), try picture(isReduced: false))
        func spot(_ part: CGFloat) -> CGRect {
            let point = arrow.route.point(at: arrow.route.length * part)
            return CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2)
        }
        XCTAssertGreaterThan(faded.inkCount(in: spot(0.9), above: 10), 0)
        XCTAssertEqual(faded.inkCount(in: spot(0.9), above: 100), 0)
        XCTAssertEqual(drawn.inkCount(in: spot(0.9), above: 10), 0)
        XCTAssertGreaterThan(drawn.inkCount(in: spot(0.2), above: 100), 0)
    }

    @MainActor
    func testTheViewDrawsOffScreenInBothSchemes() throws {
        for isDark in [false, true] {
            let laidOut = DiagramLayout.layout(DiagramFixture.square.diagram, in: size, typesetter: PlainTypesetter()).settled()
            let image = try XCTUnwrap(ImageRenderer(content: DiagramView(laidOut: laidOut, progress: .complete, isDark: isDark)).cgImage)
            XCTAssertEqual(CGFloat(image.width), size.width)
        }
    }

    func testEveryTextIsLegibleEvenWhenItStepsBack() {
        for theme in [CanvasTheme.light, .dark] {
            XCTAssertGreaterThan(theme.ink.mixed(with: theme.paper, DiagramShade.text).contrast(with: theme.paper), 4.5)
            XCTAssertGreaterThan((theme.isDark ? CanvasTheme.coral : CanvasTheme.ember).contrast(with: theme.paper), 4.5)
        }
        XCTAssertGreaterThan(CanvasTheme.text(on: CanvasTheme.coral).contrast(with: CanvasTheme.coral), 4.5)
        XCTAssertGreaterThan(CanvasTheme.cream.contrast(with: DiagramShade.deepSage), 4.5)
    }

    // MARK: Words

    func testPlainTextIsReadable() {
        XCTAssertEqual(PlainLatex.readable(#"\varphi"#), "φ")
        XCTAssertEqual(PlainLatex.readable(#"\Hom(U \otimes V, W)"#), "Hom(U ⊗ V, W)")
        XCTAssertEqual(PlainLatex.readable("P T P^{-1}"), "P T P⁻¹")
        XCTAssertEqual(PlainLatex.readable("H_1(A)"), "H₁(A)")
        XCTAssertEqual(PlainLatex.readable(#"\bar\varphi"#), "φ\u{304}")
        XCTAssertEqual(PlainLatex.readable(#"\mathbb{R}^{n}"#), "ℝⁿ")
        XCTAssertEqual(PlainLatex.readable(#"\frac{a"#), "a")
        XCTAssertEqual(PlainLatex.readable(#"\"#), "")
    }

    func testVoiceOverHearsTheMaps() {
        let laidOut = DiagramLayout.layout(DiagramFixture.triangle.diagram, in: size, typesetter: BoxTypesetter())
        XCTAssertEqual(
            laidOut.spokenSummary,
            "Kill the kernel first. φ from G to H. π from G to G/K, onto. φ\u{304} from G/K to H, dashed. G, H, G/K commutes."
        )
    }
}

/// One moment of a diagram as pixels at scale 1.
private struct Picture {
    private let context: CGContext
    private let paper: [UInt8]
    private let bytes: UnsafeMutablePointer<UInt8>

    init(_ scene: DiagramScene, _ size: CGSize) throws {
        let (width, height) = (Int(size.width), Int(size.height))
        context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        DiagramPainter(theme: .light, scene: scene, typesetter: BoxTypesetter(), cg: context).paint()
        bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        paper = (0 ..< 3).map { [bytes] in bytes[$0] }
    }

    func inkCount(in frame: CGRect, above least: Int = 40) -> Int {
        let area = frame.intersection(CGRect(x: 0, y: 0, width: context.width, height: context.height)).integral
        guard !area.isNull else { return 0 }
        return (Int(area.minY) ..< min(Int(area.maxY), context.height)).reduce(0) { count, y in
            count + (Int(area.minX) ..< min(Int(area.maxX), context.width)).filter { x in
                (0 ..< 3).contains { abs(Int(bytes[(y * context.width + x) * 4 + $0]) - Int(paper[$0])) > least }
            }.count
        }
    }
}
