import CoreGraphics
import XCTest
@testable import WispCanvas

/// Whether a label can be told to belong to its mark and to nothing else.
final class MarkLabelTests: XCTestCase {
    private let screen = CGSize(width: 800, height: 500)
    private var bounds: CGRect { CGRect(origin: .zero, size: screen) }

    /// A white screen with words, drawn as rows of narrow bars.
    private func texture(_ words: [CGRect]) throws -> ScreenTexture {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 500, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        for word in words {
            for x in stride(from: word.minX, to: word.maxX, by: 4) {
                context.fill(CGRect(x: x, y: screen.height - word.maxY, width: 2, height: word.height))
            }
        }
        return try XCTUnwrap(ScreenTexture(try XCTUnwrap(context.makeImage()), size: screen))
    }

    private func tags(_ marks: [DrawCommand], _ texture: ScreenTexture?) -> (shapes: [MarkShape], tags: [MarkTag]) {
        let shapes = MarkSheet(marks: marks, size: screen, screenshot: screen, screen: 1, texture: texture).shapes
        return (shapes, MarkLabels(bounds: bounds, texture: texture).placed(shapes))
    }

    /// Level with its mark or over its middle, and near. A pin points one way already, so its label has to be level.
    private func isAttached(_ tag: MarkTag, to shape: MarkShape) -> Bool {
        let (frame, anchor) = (tag.frame, shape.anchor)
        let isLevel = (frame.minX >= anchor.maxX || frame.maxX <= anchor.minX) && (anchor.minY ... anchor.maxY).contains(frame.midY)
        let isPin = if case .pin = shape.kind { true } else { false }
        let isOver = !isPin && frame.minX <= anchor.midX && frame.maxX >= anchor.midX
        return frame.distance(to: anchor) <= 9 && (isLevel || isOver || (!isPin && anchor.minX <= frame.midX && anchor.maxX >= frame.midX))
    }

    func testALabelIsAttachedOrHasALineThatTouchesItsMark() throws {
        var random = SeededRandom(seed: 31)
        var lines = 0
        for round in 0 ..< 60 {
            let words = (0 ..< 40).map { _ in
                CGRect(x: .random(in: 0 ... 700, using: &random), y: (CGFloat.random(in: 0 ... 23, using: &random)).rounded() * 20 + 6, width: 80, height: 10)
            }
            let spot = CGPoint(x: Int.random(in: 60 ... 740, using: &random), y: Int.random(in: 60 ... 440, using: &random))
            let marks: [DrawCommand] = [
                .step(number: 1, at: spot, label: "Open the list"), .underline(at: CGPoint(x: spot.y, y: spot.x / 2), width: 90, label: "This one"),
                .circle(around: CGRect(x: 780 - spot.x, y: spot.y, width: 40, height: 20), label: "Right here"),
            ]
            let (shapes, tags) = tags(marks, try texture(words))
            XCTAssertEqual(tags.count, 3)
            for (shape, tag) in zip(shapes, tags) {
                guard let leader = tag.leader else {
                    XCTAssertTrue(isAttached(tag, to: shape), "round \(round): \(shape.kind) at \(shape.anchor), label at \(tag.frame)")
                    continue
                }
                lines += 1
                let ink = shape.routes.flatMap { $0 }.map { $0.distance(to: leader.from) }.min() ?? .infinity
                XCTAssertLessThan(ink, 0.01, "round \(round): the line starts on the mark")
                XCTAssertLessThan(tag.frame.distance(to: leader.to), 0.01, "round \(round): and ends at the label")
            }
        }
        XCTAssertGreaterThan(lines, 10)
    }

    func testAPinLabelBreaksBeforeItLeavesItsRow() throws {
        // Room for "Reports" next to the pin, but not for "Open Reports".
        let words = (1 ..< 12).map { CGRect(x: 40, y: CGFloat($0) * 40, width: 60, height: 10) }
        let wall = (0 ..< 40).map { CGRect(x: 230, y: CGFloat($0) * 12, width: 500, height: 10) }
        let texture = try texture(words + wall)
        let (shapes, tags) = tags([.step(number: 1, at: CGPoint(x: 70, y: 165), label: "Open Reports")], texture)
        XCTAssertNil(tags[0].leader)
        XCTAssertGreaterThan(tags[0].frame.height, 40, "two lines")
        XCTAssertEqual(tags[0].frame.midY, shapes[0].anchor.midY, accuracy: 4)
        XCTAssertEqual(texture.edges(in: tags[0].frame), 0)
    }

    /// A list at the edge of the screen: left of a word there is room for the pin, but not for its label.
    func testAPinGoesWhereItsLabelHasRoomBesideIt() throws {
        for label in ["Open Reports", "Open the reports", "Then pick this list"] {
            for spot in [80, 85, 89] as [CGFloat] {
                let words = (1 ..< 12).map { CGRect(x: 64, y: CGFloat($0) * 34, width: 50, height: 10) }
                let (shapes, tags) = tags([.step(number: 1, at: CGPoint(x: spot, y: 3 * 34 + 5), label: label)], try texture(words))
                XCTAssertNil(tags[0].leader, "\(label), \(spot)")
                XCTAssertEqual(tags[0].frame.midY, shapes[0].anchor.midY, accuracy: 4, "\(label), \(spot)")
                for word in words { XCTAssertGreaterThan(tags[0].frame.distance(to: word), 3, "\(label), \(spot)") }
            }
        }
    }

    func testALabelKeepsAwayFromTheWordsOfAnotherRow() throws {
        // Something to read right of the marked words and all around. Only the far left of the next row looks free.
        let words = [CGRect(x: 300, y: 200, width: 100, height: 10), CGRect(x: 40, y: 224, width: 70, height: 10)]
        let texture = try texture(words)
        let (_, tags) = tags([.underline(at: CGPoint(x: 300, y: 212), width: 100, label: "The filter")], texture)
        XCTAssertNil(tags[0].leader)
        XCTAssertGreaterThan(tags[0].frame.minX, 200, "not next to the words on the left")
    }

    func testALineBetweenTwoRowsIsNoWord() throws {
        let rule = CGRect(x: 100, y: 160, width: 600, height: 1)
        let labels = MarkLabels(bounds: bounds, texture: try texture([]))
        XCTAssertEqual(labels.placed([]).count, 0)
        let context = try texture([rule])
        let shapes = MarkSheet(marks: [.step(number: 1, at: CGPoint(x: 400, y: 200), label: "Here")], size: screen, screenshot: screen, screen: 1, texture: context).shapes
        XCTAssertNil(MarkLabels(bounds: bounds, texture: context).placed(shapes)[0].leader)
    }

    // MARK: Ink

    func testABoxInDenseTextGetsAFinerPen() throws {
        let around = CGRect(x: 100, y: 200, width: 300, height: 60)
        func shape(_ words: [CGRect]) throws -> MarkShape { tags([.box(around: around)], try texture(words)).shapes[0] }
        XCTAssertFalse(try shape([]).isFine)
        XCTAssertFalse(try shape([around.insetBy(dx: 30, dy: 25)]).isFine, "its own words do not count")
        XCTAssertTrue(try shape([CGRect(x: 120, y: 180, width: 200, height: 12), CGRect(x: 120, y: 266, width: 200, height: 12)]).isFine)
        XCTAssertFalse(tags([.box(around: around)], nil).shapes[0].isFine)
    }

    /// All three can be seen, also at the edge of the screen, and nothing else looks like one of them.
    func testTheSparksTurnToWhereThereIsRoom() {
        let all = bounds, middle = CGPoint(x: screen.width / 2, y: screen.height / 2)
        for x in [1, 4, middle.x, all.maxX - 4, all.maxX - 1] {
            for y in [1, 4, middle.y, all.maxY - 4, all.maxY - 1] {
                let sheet = tags([.point(at: CGPoint(x: x, y: y), label: "Here")], nil)
                let isCorner = x != middle.x && y != middle.y, room = isCorner ? all : all.insetBy(dx: 4, dy: 4)
                XCTAssertTrue(sheet.shapes[0].routes.joined().allSatisfy(room.contains), "\(x) \(y)")
                XCTAssertNil(sheet.tags[0].leader, "\(x) \(y)")
            }
        }
        let usual = tags([.point(at: middle)], nil).shapes[0]
        XCTAssertTrue(usual.routes.joined().allSatisfy { $0.y < middle.y }, "They stand above it wherever they can")
    }

    func testASlipHasACreamRimUnderItsLine() throws {
        let sheet = MarkSheet(marks: [.point(at: CGPoint(x: 400, y: 300), label: "Here")], size: screen, screenshot: screen, screen: 1)
        let tag = try XCTUnwrap(sheet.elements(.light).first { $0.key == .tag(0) })
        guard case let .stroke(rim, _, cream, _) = tag.parts[0] else { return XCTFail("the rim comes first") }
        let lines = tag.parts.compactMap { part -> (InkStroke, InkColor)? in
            guard case let .stroke(stroke, _, color, _) = part else { return nil }
            return (stroke, color)
        }
        XCTAssertEqual(cream, CanvasTheme.brandCream)
        XCTAssertEqual(lines.last?.1, CanvasTheme.brandPlum)
        XCTAssertEqual(rim.points, lines.last?.0.points)
        XCTAssertTrue(zip(rim.halfWidths, lines.last?.0.halfWidths ?? []).allSatisfy { abs($0 - $1 - 1.5) < 0.001 })
    }
}
