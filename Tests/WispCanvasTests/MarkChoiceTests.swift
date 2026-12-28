import CoreGraphics
import XCTest
@testable import WispCanvas

/// What a headline, a button, some words in a text, a bar and an empty place get.
final class MarkChoiceTests: XCTestCase {
    private var screen = CGSize(width: 900, height: 600)

    /// Dark on white, unless told otherwise.
    private func texture(_ size: CGSize? = nil, ground: CGColor = CGColor(gray: 1, alpha: 1), _ draw: (CGContext) -> Void) throws -> ScreenTexture {
        let size = size ?? screen
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(ground)
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        draw(context)
        return try XCTUnwrap(ScreenTexture(try XCTUnwrap(context.makeImage()), size: size))
    }

    /// Words as rows of bars, as dense as letters of that height.
    private func words(_ context: CGContext, _ rect: CGRect) {
        let step = max(4, (rect.height * 0.35).rounded())
        for x in stride(from: rect.minX, to: rect.maxX, by: step) { context.fill(CGRect(x: x, y: rect.minY, width: step / 2, height: rect.height)) }
    }

    private func placed(_ mark: DrawCommand, _ texture: ScreenTexture, on size: CGSize? = nil, isControl: Bool = false) -> MarkSheet.Placed? {
        MarkSheet(marks: [mark], size: size ?? screen, screenshot: size ?? screen, screen: 1, texture: texture, controls: isControl ? [0] : []).placed.first
    }

    private func shape(_ mark: DrawCommand, _ texture: ScreenTexture) throws -> MarkShape { try XCTUnwrap(placed(mark, texture)).shape }

    // MARK: Headlines

    /// The first sentence about a page is mostly about its headline, and that mostly has two lines. The owner saw a box around it.
    func testAHeadlineOnSeveralLinesGetsALineUnderEachOfThem() throws {
        for (guess, height, step) in [(CGRect(x: 60, y: 88, width: 752, height: 102), CGFloat(34), CGFloat(50)), (CGRect(x: 60, y: 316, width: 534, height: 73), 23, 36), (CGRect(x: 70, y: 105, width: 700, height: 124), 44, 64)] {
            let first = CGRect(x: guess.minX + 2, y: guess.minY + 6, width: guess.width - 6, height: height)
            let second = CGRect(x: first.minX, y: first.minY + step, width: first.width * 0.5, height: height)
            let page = try texture { self.words($0, first); self.words($0, second) }
            for mark in [DrawCommand.circle(around: guess), .box(around: guess)] {
                let shape = try shape(mark, page)
                XCTAssertEqual(shape.kind, .line, "\(guess)")
                XCTAssertEqual(shape.routes.count, 2)
                for (route, line) in zip(shape.routes, [first, second]) {
                    XCTAssertTrue(route.allSatisfy { $0.y > line.maxY && $0.y < line.maxY + step - height }, "\(route[0]) under \(line)")
                    XCTAssertEqual(route.map(\.x).max() ?? 0, line.maxX, accuracy: 14)
                }
            }
        }
    }

    func testOneLineOfAVeryLargeTitleGetsNoBox() throws {
        let title = CGRect(x: 60, y: 200, width: 700, height: 74)
        let page = try texture { self.words($0, title); self.words($0, title.offsetBy(dx: 0, dy: 110)) }
        XCTAssertEqual(try shape(.circle(around: title.insetBy(dx: -4, dy: -14)), page).kind, .line)
        let short = CGRect(x: 60, y: 200, width: 330, height: 74)
        XCTAssertEqual(try shape(.circle(around: short.insetBy(dx: -4, dy: -14)), try texture { self.words($0, short) }).kind, .loop)
    }

    // MARK: Words in a text

    private static let row = [(100, 150), (156, 206), (212, 262), (268, 330), (336, 356), (362, 420)].map { CGRect(x: $0.0, y: 200, width: $0.1 - $0.0, height: 12) }

    /// A loop has no room there: it would be a box with round corners.
    func testWordsInATextAreHighlightedAndWordsThatStandAloneGetALoop() throws {
        let text = try texture { context in for y in [-20.0, 0, 20] { Self.row.forEach { self.words(context, $0.offsetBy(dx: 0, dy: y)) } } }
        let meant = Self.row[1].union(Self.row[2])
        let shape = try shape(.circle(around: meant.insetBy(dx: -1, dy: -3)), text)
        XCTAssertEqual(shape.kind, .marker)
        XCTAssertTrue(shape.anchor.insetBy(dx: -1, dy: -1).contains(meant))
        XCTAssertEqual(try self.shape(.circle(around: meant), try texture { self.words($0, meant) }).kind, .loop)
    }

    func testAHighlighterNeverPaintsEmptyPaper() throws {
        let page = try texture { self.words($0, Self.row[0]) }
        XCTAssertNil(placed(.marker(over: CGRect(x: 500, y: 198, width: 160, height: 16)), page))
        XCTAssertNotNil(placed(.marker(over: Self.row[0]), page))
        XCTAssertNotNil(MarkSheet(marks: [.marker(over: CGRect(x: 500, y: 198, width: 160, height: 16))], size: screen, screenshot: screen, screen: 1).placed.first, "without a picture nobody knows")
    }

    /// Where two see-through strokes lie on each other, a stripe gets darker.
    /// Claude sent the highlighter for a whole triangle, and it struck out a letter and a piece of one side.
    func testAHighlighterOverADrawingIsATint() throws {
        let area = CGRect(x: 300, y: 200, width: 242, height: 180)
        let page = try texture { context in
            context.setLineWidth(2)
            context.addLines(between: [CGPoint(x: 310, y: 370), CGPoint(x: 520, y: 370), CGPoint(x: 520, y: 215), CGPoint(x: 310, y: 370)])
            context.strokePath()
            self.words(context, CGRect(x: 400, y: 260, width: 12, height: 14))
        }
        XCTAssertEqual(try shape(.marker(over: area, label: "the shape"), page).kind, .area)
        let text = try texture { context in for row in 0 ..< 4 { self.words(context, CGRect(x: 300, y: 200 + CGFloat(row) * 26, width: row == 3 ? 90 : 420, height: 14)) } }
        XCTAssertEqual(try shape(.marker(over: CGRect(x: 298, y: 196, width: 426, height: 100)), text).kind, .marker, "a paragraph is still words")
    }

    func testStrokesOverLinesThatStandCloseTogetherDoNotOverlap() throws {
        let lines = [0, 1, 2].map { CGRect(x: 100, y: 200 + CGFloat($0) * 19, width: 400, height: 14) }
        let page = try texture { context in lines.forEach { self.words(context, $0) } }
        let shape = try shape(.marker(over: CGRect(x: 98, y: 198, width: 404, height: 56)), page)
        XCTAssertEqual(shape.zones.count, 3)
        for (upper, lower) in zip(shape.zones, shape.zones.dropFirst()) { XCTAssertLessThanOrEqual(upper.maxY, lower.minY) }
        for (zone, line) in zip(shape.zones, lines) { XCTAssertTrue(zone.minY <= line.minY && zone.maxY >= line.maxY) }
    }

    /// The lines of a table stand close to its numbers, and are no button.
    func testANumberInATableIsNoButton() throws {
        let number = CGRect(x: 420, y: 205, width: 38, height: 11)
        let page = try texture { context in
            context.setFillColor(CGColor(gray: 0.8, alpha: 1))
            for y in stride(from: 133.0, to: 400, by: 22) { context.fill(CGRect(x: 40, y: y, width: 800, height: 1)) }
            for x in stride(from: 40.0, to: 850, by: 105) { context.fill(CGRect(x: x, y: 133, width: 1, height: 260)) }
            context.setFillColor(CGColor(gray: 0.1, alpha: 1))
            for y in stride(from: 139.0, to: 390, by: 22) { self.words(context, CGRect(x: 420, y: y, width: 38, height: 11)) }
        }
        let shape = try shape(.circle(around: number.insetBy(dx: 1, dy: -2)), page)
        XCTAssertEqual(shape.kind, .marker)
        XCTAssertLessThan(shape.anchor.height, 21)
    }

    // MARK: Buttons

    /// The thin upper and lower edge of a button is no line of text.
    func testALoopGoesAroundTheWholeButtonAndNotItsWords() throws {
        for (button, corner) in [(CGRect(x: 300, y: 200, width: 99, height: 41), CGFloat(8)), (CGRect(x: 300, y: 200, width: 132, height: 37), 18), (CGRect(x: 300, y: 200, width: 153, height: 37), 4)] {
            for isFilled in [false, true] {
                let page = try texture { context in
                    context.addPath(CGPath(roundedRect: button, cornerWidth: corner, cornerHeight: corner, transform: nil))
                    context.setFillColor(CGColor(red: 0.1, green: 0.3, blue: 0.8, alpha: 1))
                    if isFilled { context.fillPath() } else { context.strokePath() }
                    context.setFillColor(CGColor(gray: isFilled ? 1 : 0.1, alpha: 1))
                    self.words(context, CGRect(x: button.midX - 26, y: button.midY - 7, width: 52, height: 13))
                }
                for (dx, dy) in [(0, 0), (3, -2), (-6, 5)] as [(CGFloat, CGFloat)] {
                    let shape = try shape(.circle(around: button.offsetBy(dx: dx, dy: dy)), page)
                    XCTAssertEqual(shape.kind, .loop)
                    let inner = button.insetBy(dx: 1, dy: 1)
                    XCTAssertFalse(shape.routes[0].contains { inner.contains($0) && $0.x > button.minX + corner && $0.x < button.maxX - corner }, "\(button) \(isFilled) \(dx)")
                    XCTAssertEqual(shape.anchor.midY, button.midY, accuracy: 4)
                }
            }
        }
    }

    func testARoundButtonWithASignGetsALoop() throws {
        for side in [38.0, 61] {
            let button = CGRect(x: 400, y: 300, width: side, height: side)
            let page = try texture(ground: CGColor(gray: 0.2, alpha: 1)) { context in
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fillEllipse(in: button)
                context.setFillColor(CGColor(gray: 0.1, alpha: 1))
                context.fill(CGRect(x: button.midX - 2, y: button.midY - 8, width: 4, height: 10))
                context.fill(CGRect(x: button.midX - 2, y: button.midY + 5, width: 4, height: 4))
            }
            XCTAssertTrue(try shape(.circle(around: button), page).kind.isRound)
        }
    }

    /// When the app knows the control, its frame counts and nothing else.
    func testAKnownControlGetsItsWholeFrame() throws {
        let control = CGRect(x: 300, y: 200, width: 180, height: 40)
        let page = try texture { self.words($0, CGRect(x: 312, y: 213, width: 60, height: 13)) }
        let shape = try XCTUnwrap(placed(.circle(around: control), page, isControl: true)).shape
        XCTAssertEqual(shape.kind, .loop)
        XCTAssertTrue(shape.anchor.contains(control))
    }

    // MARK: Things

    /// The one bar that sticks out. A tint would lie right on it.
    func testATallBarGetsATallLoop() throws {
        let bar = CGRect(x: 400, y: 200, width: 34, height: 245)
        let page = try texture { $0.fill(bar) }
        let shape = try shape(.circle(around: bar), page)
        XCTAssertEqual(shape.kind, .loop)
        XCTAssertFalse(shape.routes[0].contains { bar.contains($0) })
        XCTAssertGreaterThan(shape.anchor.width, bar.width + 14)
        XCTAssertLessThan(shape.anchor.width, bar.width + 44)
    }

    /// A tint whose edge struck through a row was the second thing that looked bad.
    func testATintOverAListEndsBetweenItsRows() throws {
        let rows = (0 ..< 8).map { CGRect(x: 120, y: 100 + CGFloat($0) * 38, width: 420, height: 13) }
        let page = try texture { context in rows.forEach { self.words(context, $0) } }
        for shift in stride(from: -14.0, through: 14, by: 4) {
            let shape = try shape(.box(around: CGRect(x: 110, y: 168 + shift, width: 440, height: 114)), page)
            XCTAssertEqual(shape.kind, .area)
            for edge in [shape.anchor.minY, shape.anchor.maxY] { XCTAssertFalse(rows.contains { edge > $0.minY - 1 && edge < $0.maxY + 1 }, "\(shift): \(edge)") }
        }
    }

    // MARK: Large screens

    func testTheSameLinesAreFoundOnEveryScreen() throws {
        for size in [CGSize(width: 1600, height: 1000), CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1440), CGSize(width: 3840, height: 2160)] {
            let lines = (0 ..< 7).map { CGRect(x: 600, y: 300 + CGFloat($0) * 19, width: 440, height: 13) }
            let page = try texture(size) { context in lines.forEach { self.words(context, $0) } }
            let found = MarkGround(bounds: CGRect(origin: .zero, size: size), texture: page).lines(around: CGRect(x: 600, y: 298, width: 440, height: 134), page)
            XCTAssertEqual(found.count, 7, "\(size)")
        }
    }

    // MARK: Colors

    private let orange = CGColor(srgbRed: 1, green: 0.36, blue: 0.21, alpha: 1)

    /// Dark ink on orange looked like dirt. Cream does not.
    func testOnOrangeEverythingIsCream() throws {
        let words = CGRect(x: 200, y: 200, width: 200, height: 24)
        let page = try texture(ground: orange) { context in
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            self.words(context, words)
        }
        let highlighted = try shape(.marker(over: words), page)
        XCTAssertEqual(highlighted.kind, .line, "A wash would make the light letters gray")
        let sheet = MarkSheet(marks: [.circle(around: words, label: "Here")], size: screen, screenshot: screen, screen: 1, texture: page)
        let fills = sheet.elements(.light).flatMap(\.parts).compactMap { part -> InkColor? in
            switch part {
            case let .fill(_, color), let .stroke(_, _, color, _): return color
            case .text, .area: return nil
            }
        }
        let cream = MarkTint.cream.ink
        XCTAssertFalse(fills.isEmpty)
        XCTAssertTrue(fills.allSatisfy { $0.red == cream.red && $0.green == cream.green && $0.blue == cream.blue })
        XCTAssertNil(MarkTint.wash(on: [InkColor(0xFF5C35)], strength: 0.1))
    }

    // MARK: The companion and its label

    /// When it rests below, the pen ends there, and the companion does not cross the words.
    func testALoopEndsOnTheSideWhereTheCompanionRests() throws {
        let words = CGRect(x: 300, y: 300, width: 140, height: 20)
        let below = try XCTUnwrap(placed(.circle(around: words, label: "here"), try texture { self.words($0, words) }))
        XCTAssertGreaterThan(below.tag.ember.y, words.maxY)
        XCTAssertGreaterThan(below.pen.nib(at: 1).y, words.maxY)
        let above = try XCTUnwrap(placed(.circle(around: words, label: "here"), try texture { context in
            self.words(context, words)
            for y in stride(from: 336.0, to: 590, by: 16) { self.words(context, CGRect(x: 20, y: y, width: 860, height: 12)) }
            self.words(context, CGRect(x: 20, y: 304, width: 250, height: 12))
            self.words(context, CGRect(x: 470, y: 304, width: 400, height: 12))
        }))
        XCTAssertLessThan(above.tag.ember.y, words.minY)
        XCTAssertLessThan(above.pen.nib(at: 1).y, words.minY)
    }

    /// Two rows below, it would seem to be about something else.
    func testWithoutAPlaceBesideItsMarkThereIsNoLabel() throws {
        let words = CGRect(x: 300, y: 300, width: 60, height: 12)
        let page = try texture { context in
            for y in stride(from: 12.0, to: 590, by: 18) where y != 300 { self.words(context, CGRect(x: 10, y: y, width: 880, height: 12)) }
            self.words(context, CGRect(x: 10, y: 300, width: 250, height: 12))
            self.words(context, CGRect(x: 380, y: 300, width: 500, height: 12))
            self.words(context, words)
        }
        let crowded = try XCTUnwrap(placed(.circle(around: words, label: "lower than ours"), page))
        XCTAssertNil(crowded.tag.text)
        XCTAssertLessThan(crowded.shape.anchor.distance(to: crowded.tag.ember), 30)
        XCTAssertNotNil(try XCTUnwrap(placed(.circle(around: words, label: "lower than ours"), try texture { self.words($0, words) })).tag.text)
    }

    // MARK: The pen

    private func distance(from point: CGPoint, to way: [CGPoint]) -> CGFloat {
        zip(way, way.dropFirst()).map { from, to in
            let (dx, dy) = (to.x - from.x, to.y - from.y)
            let part = max(0, min(1, ((point.x - from.x) * dx + (point.y - from.y) * dy) / (dx * dx + dy * dy)))
            return point.distance(to: from.moved(toward: to, by: part))
        }.min() ?? .infinity
    }

    /// The best known proof of Pythagoras is squares on the sides of a triangle.
    func testShapesWithCornersKeepThem() throws {
        let shapes: [String: [(CGFloat, CGFloat)]] = [
            "square": [(110, 340), (425, 340), (425, 555), (110, 555), (110, 340)], "tilted": [(300, 100), (500, 200), (400, 400), (200, 300), (300, 100)],
            "rectangle": [(100, 100), (700, 100), (700, 180), (100, 180), (102, 101)], "triangle": [(200, 100), (600, 500), (200, 500), (200, 100)],
            "ell": [(100, 100), (200, 100), (200, 300), (400, 300), (400, 400), (100, 400), (100, 100)], "bracket": [(300, 100), (200, 100), (200, 400), (300, 400)],
        ]
        for (name, places) in shapes {
            let way = places.map { CGPoint(x: $0.0, y: $0.1) }
            let route = MarkShape.pen(way, 0, "").routes[0]
            for point in route { XCTAssertLessThan(distance(from: point, to: way), 4, "\(name) \(point)") }
            for corner in way { XCTAssertLessThan(route.map { $0.distance(to: corner) }.min() ?? 99, 5, name) }
        }
    }

    func testACircleSentAsEightPlacesStaysRound() {
        let center = CGPoint(x: 400, y: 300)
        let places = (0 ... 8).map { CGPoint(x: center.x + 120 * cos(CGFloat($0) * .pi / 4), y: center.y + 120 * sin(CGFloat($0) * .pi / 4)) }
        for point in MarkShape.pen(places, 0, "").routes[0] { XCTAssertEqual(point.distance(to: center), 120, accuracy: 4) }
    }
}
