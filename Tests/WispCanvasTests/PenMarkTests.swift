import CoreGraphics
import XCTest
@testable import WispCanvas

/// The free pen and the highlighter.
final class PenMarkTests: XCTestCase {
    private let screen = CGSize(width: 800, height: 500)
    private var bounds: CGRect { CGRect(origin: .zero, size: screen) }

    private func commands(_ line: String) -> [DrawCommand] {
        var splitter = StreamSplitter()
        return (splitter.feed(line) + splitter.finish()).compactMap { if case let .draw(command) = $0 { command } else { nil } }
    }

    private func shape(_ command: DrawCommand, _ texture: ScreenTexture? = nil) throws -> MarkShape {
        try XCTUnwrap(MarkSheet(marks: [command], size: screen, screenshot: screen, screen: 1, texture: texture).shapes.first)
    }

    // MARK: The lines

    func testReadsBothLines() {
        let places = [CGPoint(x: 1, y: 2), CGPoint(x: 30, y: 40), CGPoint(x: 50.5, y: 6)]
        XCTAssertEqual(commands("@pen 1 2 30 40 50.5 6 \"The curve\" s2"), [.pen(through: places, label: "The curve", screen: 2)])
        XCTAssertEqual(commands("@pen 1 2 30 40"), [.pen(through: Array(places.prefix(2)))])
        XCTAssertEqual(commands("@pen 1 2 30 40 s3"), [.pen(through: Array(places.prefix(2)), screen: 3)])
        XCTAssertEqual(commands("@marker 10 20 300 18 \"Here\" s2"), [.marker(over: CGRect(x: 10, y: 20, width: 300, height: 18), label: "Here", screen: 2)])
        let many = (0 ..< CanvasLimits.places).map { "\($0) 5" }.joined(separator: " ")
        XCTAssertEqual(commands("@pen " + many).count, 1)
    }

    func testDropsWhatCannotBeDrawn() {
        let many = (0 ... CanvasLimits.places).map { "\($0) 5" }.joined(separator: " ")
        for line in [
            "@pen", "@pen 1 2", "@pen 1 2 3", "@pen 1 2 3 4 5", "@pen \"x\" 1 2 3 4", "@pen 1 2 \"x\" 3 4", "@pen 5 5 5 5", "@pen " + many, "@marker 1 2 3", "@marker 1 2 0 4", "@marker 1 2 3 4 5",
        ] { XCTAssertEqual(commands(line), [], line) }
    }

    // MARK: The pen

    /// A tangent has two places, and is as straight as a line drawn by hand.
    func testTwoPlacesGiveAStraightLine() throws {
        let (start, end) = (CGPoint(x: 100, y: 400), CGPoint(x: 500, y: 100))
        let route = try shape(.pen(through: [start, end])).routes[0]
        XCTAssertEqual([route.first, route.last], [start, end])
        for point in route { XCTAssertEqual((end.x - start.x) * (point.y - start.y), (end.y - start.y) * (point.x - start.x), accuracy: 0.01) }
    }

    func testACurveGoesThroughEveryPlaceAndNeverFarBeyond() throws {
        let places = stride(from: 0.0, through: 1, by: 0.1).map { CGPoint(x: 100 + 500 * $0, y: 250 - 180 * sin($0 * 2 * .pi)) }
        let route = try shape(.pen(through: places)).routes[0]
        for place in places { XCTAssertLessThan(route.map { $0.distance(to: place) }.min() ?? 99, 0.01) }
        for point in route {
            let true_y = 250 - 180 * sin((point.x - 100) / 500 * 2 * .pi)
            XCTAssertEqual(point.y, true_y, accuracy: 6)
        }
        // Two places right beside each other, and a sharp turn: the usual ways to get a loop into such a curve.
        let sharp = [CGPoint(x: 100, y: 100), CGPoint(x: 102, y: 101), CGPoint(x: 400, y: 110), CGPoint(x: 400, y: 110), CGPoint(x: 120, y: 130)]
        let box = CGRect(x: 90, y: 90, width: 330, height: 50)
        for point in try shape(.pen(through: sharp)).routes[0] { XCTAssertTrue(point.x.isFinite && box.contains(point), "\(point)") }
    }

    func testItsLabelStandsAtItsEnd() throws {
        for end in [CGPoint(x: 600, y: 90), CGPoint(x: 200, y: 90), CGPoint(x: 600, y: 420)] {
            let placed = try XCTUnwrap(MarkSheet(marks: [.pen(through: [CGPoint(x: 400, y: 260), end], label: "Slope 2")], size: screen, screenshot: screen, screen: 1).placed.first)
            XCTAssertLessThan(min(placed.tag.frame.distance(to: end), placed.tag.ember.distance(to: end)), 26, "\(end)")
            for point in placed.shape.routes[0] { XCTAssertFalse(placed.tag.frame.contains(point), "The label lies on the line to \(end)") }
        }
    }

    // MARK: The highlighter

    /// Rows of narrow bars, 12 points high and 24 apart.
    private func page() throws -> ScreenTexture {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 500, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        for row in 0 ..< 10 {
            for x in stride(from: 100, to: 500, by: 4) { context.fill(CGRect(x: x, y: 500 - (100 + row * 24) - 12, width: 2, height: 12)) }
        }
        return try XCTUnwrap(ScreenTexture(try XCTUnwrap(context.makeImage()), size: screen))
    }

    func testItLiesOnItsLineOfTextAndOnNoOther() throws {
        let page = try page()
        let row = CGRect(x: 100, y: 148, width: 200, height: 12)
        for (dy, extra) in [(0.0, 0.0), (-6, 0), (6, 0), (4, 4), (-5, 6), (0, 8), (3, 11)] {
            let guess = CGRect(x: 100, y: row.minY + dy - extra / 2, width: 200, height: 12 + extra)
            let bands = try shape(.marker(over: guess), page).zones
            XCTAssertEqual(bands.count, 1)
            let band = bands[0]
            XCTAssertTrue(band.minY < row.minY && band.maxY > row.maxY, "\(guess) gave \(band)")
            XCTAssertTrue(band.minY > row.minY - 6 && band.maxY < row.maxY + 6, "\(guess) gave \(band)")
            XCTAssertEqual(band.minY - row.minY, row.maxY - band.maxY, accuracy: 1.5, "in the middle")
        }
    }

    /// The words of the page go from 100 to 498.
    func testItEndsWithTheWords() throws {
        let page = try page()
        for (left, right) in [(100.0, 498.0), (90, 560), (60, 498), (104, 490)] {
            let band = try shape(.marker(over: CGRect(x: left, y: 148, width: right - left, height: 12)), page).anchor
            XCTAssertEqual(band.minX, 100 - MarkShape.markerAir, accuracy: 1.5, "\(left)")
            XCTAssertEqual(band.maxX, 498 + MarkShape.markerAir, accuracy: 1.5, "\(right)")
        }
    }

    func testAParagraphGetsAStrokeForEachLine() throws {
        let page = try page()
        for (area, count) in [(CGRect(x: 100, y: 96, width: 380, height: 68), 3), (CGRect(x: 100, y: 120, width: 380, height: 42), 2), (CGRect(x: 90, y: 90, width: 430, height: 250), 10)] {
            let shape = try shape(.marker(over: area), page)
            XCTAssertEqual(shape.zones.count, count, "\(area)")
            for (above, below) in zip(shape.zones, shape.zones.dropFirst()) { XCTAssertLessThan(above.maxY, below.minY, "They never lie on each other") }
            XCTAssertEqual(Set(shape.zones.map(\.height)).count, 1)
        }
    }

    /// A stroke over empty paper would look like a mistake.
    func testWithoutALineOfTextThereIsNoStrokeAndWithoutAPictureItStaysAsItWasSent() throws {
        let page = try page(), area = CGRect(x: 600, y: 200, width: 100, height: 18)
        XCTAssertTrue(MarkGround(bounds: CGRect(origin: .zero, size: screen), texture: page).bands(over: area).isEmpty)
        XCTAssertEqual(try shape(.marker(over: area)).zones, [area.insetBy(dx: -MarkShape.markerAir, dy: 0)])
    }

    // MARK: Rings

    /// Three icons in a toolbar, 34 points apart.
    func testARingLeavesTheIconsBesideItInView() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 500, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        let icons = (0 ..< 3).map { CGRect(x: 100 + CGFloat($0) * 34, y: 60, width: 26, height: 26) }
        for icon in icons {
            for x in stride(from: icon.minX + 4, to: icon.maxX - 4, by: 4) { context.fill(CGRect(x: x, y: 500 - icon.maxY + 5, width: 2, height: 16)) }
        }
        let texture = try XCTUnwrap(ScreenTexture(try XCTUnwrap(context.makeImage()), size: screen))
        let (tight, usual) = try (shape(.circle(around: icons[1]), texture), shape(.circle(around: icons[1])))
        XCTAssertLessThan(tight.anchor.width, usual.anchor.width - 5)
        for icon in [icons[0], icons[2]] { XCTAssertFalse(tight.routes[0].contains { icon.insetBy(dx: 4, dy: 4).contains($0) }) }
        XCTAssertTrue(tight.anchor.contains(icons[1]))
        let alone = CGRect(x: 500, y: 300, width: 26, height: 26)
        XCTAssertEqual(try shape(.circle(around: alone), texture).anchor, try shape(.circle(around: alone)).anchor, "Nothing changes where there is room")
    }

    /// The words under it have to stay easy to read, on white and on black.
    func testWordsUnderItKeepTheirContrast() throws {
        for (paper, words) in [(0xFFFFFF, 0x1D1D1F), (0x1E1E1E, 0xE6E6E6), (0xFFFFFF, 0x4A4A4A)].map({ (InkColor($0), InkColor($1)) }) {
            let ink = try XCTUnwrap(MarkTint.wash(on: [paper], strength: 0.3))
            XCTAssertGreaterThan(ink.over(words).contrast(with: ink.over(paper)), 4, "\(paper)")
            XCTAssertGreaterThan(ink.over(paper).contrast(with: paper), 1.25, "It can be seen")
        }
    }

    // MARK: What was there before

    func testNewMarksAndLabelsKeepClearOfWhatIsThereAlready() throws {
        let ring = DrawCommand.circle(around: CGRect(x: 300, y: 200, width: 60, height: 30), label: "Kept")
        let taken = MarksView(marks: [ring], size: screen).room
        XCTAssertEqual(taken.count, 2, "The ring and its label")
        // Its label would stand right where the one of the ring is.
        let next = DrawCommand.box(around: CGRect(x: 305, y: 140, width: 50, height: 40), label: "New")
        func label(avoiding taken: [CGRect]) throws -> CGRect {
            let elements = MarkSheet(marks: [next], size: screen, screenshot: screen, screen: 1, taken: taken).elements(.light)
            return try XCTUnwrap(elements.first { $0.key == .tag(0) }).frame
        }
        XCTAssertTrue(try taken.contains(where: label(avoiding: []).intersects), "or this proves nothing")
        let free = try label(avoiding: taken)
        for area in taken { XCTAssertFalse(free.intersects(area)) }
        XCTAssertEqual(MarksView(marks: [], size: screen).room, [])
    }

    /// A label keeps clear of the ones before it, so it would jump if one of those were left out.
    func testWhatIsErasedLeavesTheOthersWhereTheyAre() throws {
        let marks: [DrawCommand] = [
            .circle(around: CGRect(x: 300, y: 200, width: 60, height: 30), label: "First"), .circle(around: CGRect(x: 380, y: 200, width: 60, height: 30), label: "The second of them"),
            .step(number: 3, at: CGPoint(x: 340, y: 260), label: "Third"),
        ]
        func frames(_ marks: [DrawCommand], without erased: Set<Int> = []) -> [InkElement.Key: CGRect] {
            let elements = MarkSheet(marks: marks, size: screen, screenshot: screen, screen: 1, erased: erased).elements(.light)
            return Dictionary(uniqueKeysWithValues: elements.map { ($0.key, $0.frame) })
        }
        let all = frames(marks), rest = frames(marks, without: [0])
        XCTAssertEqual(rest, all.filter { ![.mark(0), .tag(0)].contains($0.key) })
        XCTAssertEqual(rest.count, 4)
        XCTAssertNotEqual(frames(Array(marks.dropFirst())).values.map(\.minX).sorted(), rest.values.map(\.minX).sorted(), "or this proves nothing")
        XCTAssertEqual(MarksView(marks: marks, size: screen, erased: [0, 1, 2]).room, [])
        let room = MarksView(marks: marks, size: screen).room, left = MarksView(marks: marks, size: screen, erased: [0]).room
        XCTAssertTrue(left.count == room.count - 2 && left.allSatisfy(room.contains), "The ring and its label")
    }
}
