import CoreGraphics
import XCTest
@testable import WispCanvas

/// Where the companion and the label stand beside a mark.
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

    private func placed(_ marks: [DrawCommand], _ texture: ScreenTexture? = nil, cues: [MarkCue] = []) -> [MarkSheet.Placed] {
        MarkSheet(marks: marks, size: screen, screenshot: screen, screen: 1, texture: texture, cues: cues).placed
    }

    /// The companion and its label together.
    private func whole(_ tag: MarkTag) -> CGRect { CGRect(center: tag.ember, size: MarkLabels.ember).union(tag.text == nil ? .null : tag.frame) }

    private func randomMark(_ random: inout SeededRandom, _ label: String) -> DrawCommand {
        let at = CGPoint(x: Int.random(in: 0 ... 760, using: &random), y: Int.random(in: 0 ... 470, using: &random))
        let size = CGSize(width: Int.random(in: 16 ... 240, using: &random), height: Int.random(in: 14 ... 40, using: &random))
        let area = CGRect(origin: at, size: size).intersection(bounds)
        return [
            .circle(around: area, label: label), .underline(at: at, width: min(size.width, 800 - at.x), label: label), .marker(over: area, label: label),
            .point(at: at, label: label), .step(number: 3, at: at, label: label),
        ].randomElement(using: &random)!
    }

    /// Whatever the page looks like, and wherever the mark is.
    func testTheyAreOnTheScreenBesideTheMarkAndNeverOnIt() throws {
        var random = SeededRandom(seed: 31)
        for round in 0 ..< 200 {
            let words = (0 ..< 40).map { _ in
                CGRect(x: .random(in: 0 ... 700, using: &random), y: (CGFloat.random(in: 0 ... 23, using: &random)).rounded() * 20 + 6, width: 80, height: 10)
            }
            let mark = randomMark(&random, ["", "Here", "what it is about", "the one that I would take, all in all"][round % 4])
            guard let item = try placed([mark], round % 5 == 0 ? nil : texture(words)).first else {
                guard case .marker = mark else { return XCTFail("round \(round): \(mark) is not there") }
                continue  // on empty paper
            }
            let whole = whole(item.tag)
            XCTAssertTrue(bounds.contains(whole), "round \(round): \(mark) has \(whole)")
            for zone in item.shape.zones { XCTAssertLessThan(whole.overlap(with: zone), 1, "round \(round): \(mark) at \(item.shape.anchor) has \(whole)") }
            XCTAssertLessThan(whole.distance(to: item.shape.anchor), 80, "round \(round): \(mark) at \(item.shape.anchor) has \(whole)")
        }
    }

    func testTheLabelIsRightBesideTheCompanionWhichIsNextToTheMark() throws {
        for (x, isLeft) in [(300, true), (760, false)] as [(CGFloat, Bool)] {
            let tag = try XCTUnwrap(placed([.step(number: 1, at: CGPoint(x: x, y: 240), label: "Open this first")])[0].tag)
            XCTAssertEqual(tag.ember.x < tag.frame.minX, isLeft, "the companion is on the side of its mark")
            XCTAssertLessThan(tag.frame.distance(to: tag.ember), 20)
            XCTAssertEqual(tag.frame.midY, tag.ember.y, accuracy: 0.5)
        }
        let alone = placed([.circle(around: CGRect(x: 300, y: 200, width: 120, height: 24))])[0].tag
        XCTAssertNil(alone.text)
        XCTAssertNotEqual(alone.ember, .zero, "It needs a place without a label, too")
    }

    func testAnAreaThatFillsTheScreenHasThemInside() throws {
        let tag = placed([.box(around: bounds.insetBy(dx: 4, dy: 4), label: "The whole map")])[0].tag
        XCTAssertTrue(bounds.contains(whole(tag)))
    }

    func testTheyPreferAPlaceWithoutWords() throws {
        // Something to read right under the mark and right of it.
        let words = [CGRect(x: 280, y: 236, width: 300, height: 12), CGRect(x: 420, y: 206, width: 200, height: 12)]
        let texture = try texture(words)
        let tag = placed([.circle(around: CGRect(x: 300, y: 200, width: 100, height: 20), label: "The filter")], texture)[0].tag
        XCTAssertLessThan(texture.edges(in: whole(tag)), 1, "\(whole(tag))")
    }

    func testAPinGoesWhereItsLabelHasRoomBesideIt() throws {
        for label in ["Open Reports", "Open the reports", "Then pick this list"] {
            for spot in [80, 85, 89] as [CGFloat] {
                let words = (1 ..< 12).map { CGRect(x: 64, y: CGFloat($0) * 34, width: 50, height: 10) }
                let item = placed([.step(number: 1, at: CGPoint(x: spot, y: 3 * 34 + 5), label: label)], try texture(words))[0]
                XCTAssertEqual(item.tag.frame.midY, item.shape.anchor.midY, accuracy: 4, "\(label), \(spot)")
                for word in words { XCTAssertLessThan(item.tag.frame.overlap(with: word), 1, "\(label), \(spot)") }
            }
        }
    }

    // MARK: One after the other

    /// The first one is gone when the second comes, so its place is free. What belongs to the same words is still there.
    func testOnlyWhatIsStillThereIsInTheWay() throws {
        let marks: [DrawCommand] = [
            .circle(around: CGRect(x: 300, y: 200, width: 100, height: 24), label: "First"), .circle(around: CGRect(x: 300, y: 150, width: 100, height: 24), label: "Second"),
        ]
        func second(_ sentences: [Int]) -> CGRect { whole(placed(marks, cues: sentences.map { MarkCue(sentence: $0) })[1].tag) }
        let ring = placed(marks)[0].shape.anchor
        XCTAssertGreaterThan(second([0, 40]).overlap(with: ring), 0, "right below it, where the first one was")
        XCTAssertLessThan(second([0, 0]).overlap(with: ring), 1)
    }

    /// In a check of a proof, and for somebody whom nobody tells which one is meant. Both the mark and its label stand there for minutes.
    func testWhatStaysIsInTheWayOfAllThatComeLater() {
        let marks: [DrawCommand] = (0 ..< 6).map {
            .circle(around: CGRect(x: 300 + CGFloat($0 % 3) * 46, y: 260 - CGFloat($0 / 3) * 40, width: 26, height: 20), label: "Number \($0)")
        }
        let cues = marks.indices.map { MarkCue(sentence: $0 * 40, stays: true) }
        let placed = placed(marks, cues: cues)
        for (first, second) in placed.indices.flatMap({ first in placed.indices.filter { $0 > first }.map { (placed[first], placed[$0]) } }) {
            XCTAssertLessThan(first.tag.frame.overlap(with: second.tag.frame), 1, "two labels")
            XCTAssertLessThan(first.shape.anchor.overlap(with: second.tag.frame), 1, "a label over a mark")
        }
    }

    func testNothingMovesWhenAnotherOneComes() {
        var random = SeededRandom(seed: 8)
        let marks = (0 ..< 8).map { _ in randomMark(&random, "Here it is") }
        let cues = [0, 0, 20, 45, 45, 45, 70, 90].map { MarkCue(sentence: $0) }
        let all = placed(marks, cues: cues)
        for count in 1 ..< marks.count {
            let some = placed(Array(marks.prefix(count)), cues: Array(cues.prefix(count)))
            for (first, second) in zip(some, all) {
                XCTAssertEqual(first.shape.anchor, second.shape.anchor)
                XCTAssertEqual(first.tag.frame, second.tag.frame)
                XCTAssertEqual(first.tag.ember, second.tag.ember)
            }
        }
    }
}
