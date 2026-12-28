import CoreGraphics
import XCTest
@testable import WispCanvas

/// Marks between words that stand close together, as in a text: they cut none, and touch none that they are not about.
final class MarkAmongWordsTests: XCTestCase {
    private let screen = CGSize(width: 800, height: 500)
    /// The words of the middle line, 6 points apart.
    private let words = [(100, 150), (156, 206), (212, 262), (268, 330), (336, 356), (362, 420)].map { CGRect(x: $0.0, y: 200, width: $0.1 - $0.0, height: 12) }

    /// Every word is a row of narrow bars, as dense as letters.
    private func texture(_ words: [CGRect], tails: [CGRect] = []) throws -> ScreenTexture {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 500, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.translateBy(x: 0, y: 500)
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: screen))
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        for word in words { for x in stride(from: word.minX, to: word.maxX, by: 4) { context.fill(CGRect(x: x, y: word.minY, width: 2, height: word.height)) } }
        for tail in tails { context.fill(tail) }
        return try XCTUnwrap(ScreenTexture(try XCTUnwrap(context.makeImage()), size: screen))
    }

    /// Three lines, 22 points apart.
    private func page() throws -> ScreenTexture { try texture([-22, 0, 22].flatMap { y in words.map { $0.offsetBy(dx: 0, dy: y) } }) }

    private func placed(_ mark: DrawCommand, _ texture: ScreenTexture) throws -> MarkSheet.Placed {
        try XCTUnwrap(MarkSheet(marks: [mark], size: screen, screenshot: screen, screen: 1, texture: texture).placed.first)
    }

    private func around(_ first: Int, _ last: Int) -> CGRect { words[first].union(words[last]).insetBy(dx: -1, dy: -3) }

    /// These stand a little further apart, as in a list. In a text there is no room for a loop, see `MarkChoiceTests`.
    func testALoopRunsBetweenItsWordsAndTheOthers() throws {
        let words = words.enumerated().map { $0.element.offsetBy(dx: CGFloat($0.offset) * 6, dy: 0) }
        func around(_ first: Int, _ last: Int) -> CGRect { words[first].union(words[last]).insetBy(dx: -1, dy: -3) }
        let page = try texture([-26, 0, 26].flatMap { y in words.map { $0.offsetBy(dx: 0, dy: y) } })
        for (first, last) in [(1, 2), (0, 1), (3, 5), (4, 5), (1, 1), (4, 4)] {
            let shape = try placed(.circle(around: around(first, last)), page).shape
            XCTAssertEqual(shape.kind, .loop, "\(first) to \(last)")
            for word in [-26.0, 0, 26].flatMap({ y in words.map { $0.offsetBy(dx: 0, dy: y) } }) {
                XCTAssertFalse(shape.routes[0].contains { word.insetBy(dx: 2, dy: 1).contains($0) }, "\(first) to \(last) runs over \(word)")
            }
            XCTAssertTrue(shape.anchor.contains(words[first].union(words[last])))
        }
    }

    /// Claude's places are often off by some letters.
    func testNoWordIsCutInTheMiddle() throws {
        let page = try page()
        for (left, right, first, last) in [(130.0, 262.0, 1, 2), (118, 262, 0, 2), (156, 290, 1, 2), (156, 306, 1, 3), (170, 246, 1, 2), (280, 300, 3, 3)] {
            let guess = CGRect(x: left, y: 199, width: right - left, height: 14)
            for mark in [DrawCommand.marker(over: guess), .circle(around: guess)] {
                let anchor = try placed(mark, page).shape.anchor
                XCTAssertTrue(anchor.contains(words[first].union(words[last]).insetBy(dx: 1, dy: 1)), "\(left) to \(right)")
                for (index, word) in words.enumerated() where index < first || index > last { XCTAssertLessThan(anchor.overlap(with: word), 12 * 4, "\(left) to \(right)") }
            }
        }
    }

    func testTheHighlighterStopsBeforeTheNextWord() throws {
        let stroke = try XCTUnwrap(try placed(.marker(over: around(1, 2)), page()).strokes.first).stroke
        let box = stroke.path().boundingBoxOfPath
        XCTAssertTrue(box.minX > words[0].maxX - 0.5 && box.maxX < words[3].minX + 0.5, "\(box)")
        XCTAssertTrue(box.minX < words[1].minX && box.maxX > words[2].maxX, "\(box)")
    }

    func testANumberGetsALoopAndAnIconACircle() throws {
        let number = CGRect(x: 300, y: 200, width: 38, height: 14), icon = CGRect(x: 500, y: 200, width: 18, height: 18)
        let page = try texture([number, icon])
        XCTAssertEqual(try placed(.circle(around: number.insetBy(dx: -2, dy: -3)), page).shape.kind, .loop)
        XCTAssertEqual(try placed(.circle(around: icon.insetBy(dx: -1, dy: -1)), page).shape.kind, .ring)
        XCTAssertEqual(try placed(.circle(around: icon.insetBy(dx: -8, dy: -6)), page).shape.kind, .ring, "a button with an icon in it")
    }

    /// A few letters of a heading hang down. They are too few to count as a part of its line.
    func testALineUnderAHeadingRunsBelowItsTails() throws {
        let heading = CGRect(x: 40, y: 100, width: 700, height: 28)
        let tails = [150, 420].map { CGRect(x: $0, y: 128, width: 4, height: 9) }
        let shape = try placed(.circle(around: heading.insetBy(dx: -2, dy: -6)), texture([heading], tails: tails)).shape
        XCTAssertEqual(shape.kind, .line)
        for tail in tails { XCTAssertFalse(shape.routes[0].contains { tail.insetBy(dx: -8, dy: -1).contains($0) }) }
    }

    /// A loop around it would be a frame.
    func testALongLineOfSmallLettersGetsALineUnderIt() throws {
        let line = CGRect(x: 60, y: 200, width: 500, height: 12)
        let shape = try placed(.circle(around: line.insetBy(dx: -2, dy: -4)), texture([line])).shape
        XCTAssertEqual(shape.kind, .line)
        XCTAssertTrue(shape.routes[0].allSatisfy { $0.y > line.maxY && $0.y < line.maxY + 10 })
    }

    func testALoopAroundAHeadingGoesAroundItsTails() throws {
        let heading = CGRect(x: 60, y: 100, width: 420, height: 28), tail = CGRect(x: 300, y: 128, width: 4, height: 9)
        let shape = try placed(.circle(around: heading.insetBy(dx: -2, dy: -4)), texture([heading], tails: [tail])).shape
        XCTAssertEqual(shape.kind, .loop)
        XCTAssertGreaterThan(shape.routes[0].map(\.y).max() ?? 0, tail.maxY + 4)
        XCTAssertFalse(shape.routes[0].contains { heading.insetBy(dx: 6, dy: 4).contains($0) || tail.insetBy(dx: -8, dy: -2).contains($0) })
    }

    // MARK: Labels

    func testAShortLabelStaysOnOneLine() throws {
        let tag = try placed(.marker(over: CGRect(x: 336, y: 199, width: 84, height: 14), label: "the cost"), page()).tag
        XCTAssertNotNil(tag.text)
        XCTAssertLessThan(tag.frame.height, 30)
    }

    // MARK: The pen

    private func distance(from point: CGPoint, to way: [CGPoint]) -> CGFloat {
        zip(way, way.dropFirst()).map { from, to in
            let (dx, dy) = (to.x - from.x, to.y - from.y)
            let part = max(0, min(1, ((point.x - from.x) * dx + (point.y - from.y) * dy) / (dx * dx + dy * dy)))
            return point.distance(to: from.moved(toward: to, by: part))
        }.min() ?? .infinity
    }

    /// A way on a map. A curve through its corners would leave the streets.
    func testAWayTurnsItsCornersWithoutSwingingOut() throws {
        let way = [CGPoint(x: 60, y: 300), CGPoint(x: 350, y: 255), CGPoint(x: 560, y: 200), CGPoint(x: 560, y: 260), CGPoint(x: 760, y: 260)]
        let route = try placed(.pen(through: way), texture([])).shape.routes[0]
        XCTAssertEqual([route.first, route.last], [way[0], way[4]])
        for point in route { XCTAssertLessThan(distance(from: point, to: way), 5, "\(point)") }
    }

    /// Five places of a parabola. Its lowest one is no corner.
    func testACurveKeepsItsRoundBottom() throws {
        let places = [-2, -1, 0, 1, 2].map { (x: CGFloat) in CGPoint(x: 400 + x * 80, y: 400 - x * x * 80) }
        let route = try placed(.pen(through: places), texture([])).shape.routes[0]
        for place in places { XCTAssertLessThan(route.map { $0.distance(to: place) }.min() ?? 99, 0.01) }
        let nearBottom = route.filter { abs($0.x - 400) < 24 }
        XCTAssertTrue(nearBottom.allSatisfy { $0.y > 385 }, "\(nearBottom)")
    }
}
