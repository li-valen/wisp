import CoreGraphics
import XCTest
@testable import WispCanvas

/// Which mark a thing gets, what color it has, and when it is drawn.
final class MarkLookTests: XCTestCase {
    private let screen = CGSize(width: 800, height: 500)
    private var bounds: CGRect { CGRect(origin: .zero, size: screen) }

    private func texture(_ ground: InkColor = InkColor(0xFFFFFF), _ words: InkColor = InkColor(0x1D1D1F), _ draw: (CGContext) -> Void = { _ in }) throws -> ScreenTexture {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 500, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.translateBy(x: 0, y: 500)
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(ground.cgColor)
        context.fill(bounds)
        context.setFillColor(words.cgColor)
        draw(context)
        return try XCTUnwrap(ScreenTexture(try XCTUnwrap(context.makeImage()), size: screen))
    }

    private func line(_ context: CGContext, _ rect: CGRect) {
        for x in stride(from: rect.minX, to: rect.maxX, by: 4) { context.fill(CGRect(x: x, y: rect.minY, width: 2, height: rect.height)) }
    }

    private func shape(_ mark: DrawCommand, _ texture: ScreenTexture? = nil) throws -> MarkShape {
        try XCTUnwrap(MarkSheet(marks: [mark], size: screen, screenshot: screen, screen: 1, texture: texture).shapes.first)
    }

    // MARK: Which mark

    func testAThingGetsTheMarkThatFitsIt() throws {
        XCTAssertEqual(try shape(.circle(around: CGRect(x: 300, y: 200, width: 26, height: 26))).kind, .ring)
        XCTAssertEqual(try shape(.box(around: CGRect(x: 300, y: 200, width: 40, height: 24))).kind, .ring)
        XCTAssertEqual(try shape(.circle(around: CGRect(x: 300, y: 200, width: 180, height: 24))).kind, .loop)
        XCTAssertEqual(try shape(.box(around: CGRect(x: 300, y: 200, width: 120, height: 30))).kind, .loop)
        XCTAssertEqual(try shape(.circle(around: CGRect(x: 300, y: 200, width: 130, height: 120))).kind, .loop, "a face in a picture")
        XCTAssertEqual(try shape(.box(around: CGRect(x: 300, y: 200, width: 130, height: 120))).kind, .area)
        XCTAssertEqual(try shape(.box(around: CGRect(x: 100, y: 100, width: 400, height: 250))).kind, .area)
        XCTAssertEqual(try shape(.circle(around: CGRect(x: 100, y: 100, width: 400, height: 250))).kind, .area)
    }

    /// The owner saw frames around whole paragraphs. A line beside the text says the same.
    func testAParagraphNeverGetsAFrame() throws {
        let page = try texture { context in
            for row in 0 ..< 5 { self.line(context, CGRect(x: 100, y: 200 + CGFloat(row) * 24, width: row == 4 ? 150 : 400, height: 12)) }
        }
        let area = CGRect(x: 96, y: 194, width: 412, height: 116)
        for mark in [DrawCommand.box(around: area), .circle(around: area)] {
            let shape = try shape(mark, page)
            XCTAssertEqual(shape.kind, .margin)
            XCTAssertTrue(shape.routes[0].allSatisfy { $0.x < 100 && $0.y > 190 && $0.y < 315 })
        }
        let two = try shape(.box(around: CGRect(x: 96, y: 194, width: 412, height: 50)), page)
        XCTAssertEqual(two.kind, .marker)
        XCTAssertEqual(two.routes.count, 2)
    }

    func testAHeadingWithItsTextIsATextToo() throws {
        let page = try texture { context in
            self.line(context, CGRect(x: 100, y: 160, width: 170, height: 20))
            for (row, width) in [400, 390, 220].enumerated() { self.line(context, CGRect(x: 100, y: 200 + CGFloat(row) * 24, width: CGFloat(width), height: 12)) }
            for (row, width) in [400, 180].enumerated() { self.line(context, CGRect(x: 100, y: 294 + CGFloat(row) * 24, width: CGFloat(width), height: 12)) }
        }
        XCTAssertEqual(try shape(.box(around: CGRect(x: 96, y: 154, width: 410, height: 184)), page).kind, .margin)
    }

    func testAPictureAListAndACardAreTinted() throws {
        let area = CGRect(x: 90, y: 90, width: 420, height: 220)
        let bars = try texture { context in
            self.line(context, CGRect(x: 100, y: 100, width: 140, height: 12))
            for bar in 0 ..< 4 { context.fill(CGRect(x: 110 + CGFloat(bar) * 60, y: 280 - CGFloat(bar) * 40, width: 40, height: 20 + CGFloat(bar) * 40)) }
        }
        let list = try texture { context in for row in 0 ..< 5 { self.line(context, CGRect(x: 100, y: 110 + CGFloat(row) * 40, width: 380, height: 12)) } }
        let card = try texture { context in
            context.stroke(area.insetBy(dx: 4, dy: 4))
            for row in 0 ..< 4 { self.line(context, CGRect(x: 110, y: 120 + CGFloat(row) * 24, width: 370, height: 12)) }
        }
        // A heading over three small cards with two lines each.
        let numbers = try texture { context in
            for (y, width) in [(100, 180), (124, 120)] as [(CGFloat, CGFloat)] { self.line(context, CGRect(x: 94, y: y, width: width, height: 13)) }
            for x in [94, 238, 382] as [CGFloat] {
                context.stroke(CGRect(x: x, y: 156, width: 126, height: 140))
                for row in 0 ..< 5 { self.line(context, CGRect(x: x + 8, y: 166 + CGFloat(row) * 26, width: 110, height: 12)) }
            }
        }
        for (name, page) in [("bars", bars), ("list", list), ("card", card), ("numbers", numbers)] { XCTAssertEqual(try shape(.box(around: area), page).kind, .area, name) }
    }

    /// Two lines right beside each other would look like a mistake.
    func testATintEndsOnTheEdgeOfItsCard() throws {
        let card = CGRect(x: 120, y: 100, width: 300, height: 180)
        let page = try texture { $0.stroke(card) }
        for (dx, dy) in [(0, 0), (4, -3), (-5, 2)] as [(CGFloat, CGFloat)] {
            let frame = try shape(.box(around: card.offsetBy(dx: dx, dy: dy)), page).anchor
            for (found, edge) in [(frame.minX, card.minX), (frame.maxX, card.maxX), (frame.minY, card.minY), (frame.maxY, card.maxY)] { XCTAssertEqual(found, edge, accuracy: 1.5) }
        }
        XCTAssertEqual(try shape(.box(around: card)).anchor, card.insetBy(dx: -4, dy: -4))
    }

    /// Claude's places are a few pixels off.
    func testALoopGoesAroundTheWholeWords() throws {
        let page = try texture { self.line($0, CGRect(x: 300, y: 200, width: 120, height: 14)) }
        for (dx, dy) in [(0, 0), (6, 3), (-7, -4), (4, -5)] as [(CGFloat, CGFloat)] {
            let shape = try shape(.circle(around: CGRect(x: 300 + dx, y: 198 + dy, width: 120, height: 18)), page)
            XCTAssertEqual(shape.anchor.midX, 360, accuracy: 3)
            XCTAssertEqual(shape.anchor.midY, 207, accuracy: 3)
            XCTAssertTrue(shape.anchor.contains(CGRect(x: 300, y: 200, width: 120, height: 14)))
        }
    }

    // MARK: Colors

    func testAMarkCanBeSeenOnEveryGround() {
        for hex in [0xFFFFFF, 0x000000, 0x1E1E1E, 0xC62828, 0xFF3B30, 0xFF6B4A, 0xF2542D, 0xFF9500, 0xFF7A00, 0x808080, 0x0A84FF, 0x34C759, 0xFFCC00, 0xE8B08A, 0x8B4513, 0xFF2D55] as [UInt32] {
            let ground = InkColor(hex), tint = MarkTint.on([ground])
            XCTAssertGreaterThan(tint.ink.distance(to: ground), 0.16, String(hex, radix: 16))
            XCTAssertGreaterThan(tint.words.contrast(with: tint.ink), 3.3)
        }
        XCTAssertEqual(MarkTint.on([]), .coral)
        XCTAssertEqual(MarkTint.on(Array(repeating: InkColor(0xFFFFFF), count: 9) + [InkColor(0xC62828)]), .coral, "one red spot on the way does not matter")
    }

    func testTheRedPartOfAPageGetsAnotherColorAndTheRestStaysCoral() throws {
        let page = try texture(InkColor(0xFFFFFF), InkColor(0xC62828)) { $0.fill(CGRect(x: 0, y: 0, width: 800, height: 200)) }
        func ink(_ y: CGFloat) throws -> InkColor {
            let sheet = MarkSheet(marks: [.circle(around: CGRect(x: 300, y: y, width: 120, height: 20))], size: screen, screenshot: screen, screen: 1, texture: page)
            guard case let .stroke(_, _, color, _)? = sheet.elements(.light)[0].parts.last else { throw XCTSkip("no line") }
            return color
        }
        XCTAssertEqual(try ink(100), MarkTint.cream.ink)
        XCTAssertEqual(try ink(350), MarkTint.coral.ink)
    }

    // MARK: Time

    func testASpanThatIsHurriedGoesOnFromWhereItIs() {
        let start = Date(timeIntervalSinceReferenceDate: 0), span = InkSpan(start: start, length: 0.6)
        let now = start.addingTimeInterval(0.2), quick = span.done(by: start.addingTimeInterval(0.3), at: now)
        XCTAssertEqual(quick.progress(at: now), span.progress(at: now), accuracy: 0.001)
        XCTAssertEqual(quick.progress(at: start.addingTimeInterval(0.3)), 1, accuracy: 0.001)
        XCTAssertEqual(span.done(by: start.addingTimeInterval(5), at: now), span, "there is time")
        let waiting = InkSpan(start: start.addingTimeInterval(1), length: 0.5).done(by: start.addingTimeInterval(0.4), at: now)
        XCTAssertEqual(waiting.start, now)
        XCTAssertEqual(waiting.end.timeIntervalSince(start), 0.4, accuracy: 0.001)
    }

    func testAMarkIsDrawnInItsTimeAndItsLabelFollows() throws {
        let start = Date(timeIntervalSinceReferenceDate: 0), pen = InkSpan(start: start.addingTimeInterval(0.4), length: 0.5)
        let cue = MarkCue(sentence: 0, pen: pen)
        let sheet = MarkSheet(marks: [.circle(around: CGRect(x: 300, y: 200, width: 120, height: 24), label: "Here")], size: screen, screenshot: screen, screen: 1, cues: [cue])
        let elements = sheet.elements(.light)
        XCTAssertEqual(elements.map(\.key), [.mark(0), .tag(0)])
        XCTAssertEqual(elements[0].span, pen)
        XCTAssertEqual(elements[1].span?.start, pen.end.addingTimeInterval(MarkBrush.labelWait), "The companion has to be there")
        let motion = InkMotion().receiving(elements, at: start)
        XCTAssertEqual(motion.progress(of: .mark(0), at: start), 0)
        XCTAssertGreaterThanOrEqual(motion.restsAt, try XCTUnwrap(elements[1].span?.end))
        var gone = cue
        (gone.isGone, gone.hasLabel) = (true, false)
        XCTAssertEqual(MarkSheet(marks: sheet.marks, size: screen, screenshot: screen, screen: 1, cues: [gone]).elements(.light).count, 0)
        XCTAssertEqual(MarkSheet(marks: sheet.marks, size: screen, screenshot: screen, screen: 1, cues: [MarkCue(sentence: 0)]).elements(.light).count, 0, "It still waits")
    }

    /// See `InkStroke.path`: the renderer draws clean edges as long as a drawing has fewer than about 7,000.
    func testSeveralLinesStayWithinOneBlockOfEdges() {
        let marks: [DrawCommand] = (0 ..< 5).map { .pen(through: [CGPoint(x: 50, y: 60 * $0 + 40), CGPoint(x: 400, y: 80 * $0 + 20), CGPoint(x: 740, y: 60 * $0 + 60)]) }
            + [.circle(around: CGRect(x: 300, y: 300, width: 300, height: 40), label: "Here")]
        var count = 0
        for case let .stroke(_, path, _, _) in MarkSheet(marks: marks, size: screen, screenshot: screen, screen: 1).elements(.light).flatMap(\.parts) { path.applyWithBlock { _ in count += 1 } }
        XCTAssertLessThan(count, 7000)
    }
}
