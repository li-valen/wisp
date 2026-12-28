import WispCanvas
import XCTest
@testable import WispSketch
@testable import WispVisuals

final class StampTests: XCTestCase {
    private func board(_ lines: String) -> String { "@board sketch \"Things\" 0..10 0..6\n" + lines }

    func testThePromptNamesOnlyWhatThereIs() {
        XCTAssertEqual(SketchPainter.stamps.last, "etc")
        for name in SketchPainter.stamps.dropLast() { XCTAssertNotNil(StampBook.drawings[name], name) }
    }

    func testTheInstructionsStayWithinTheirWords() {
        XCTAssertTrue(ScreenNote.taught.allSatisfy { ScreenNote.names.contains(String($0.dropFirst())) })
        let all = StagePrompt.rules(stamps: SketchPainter.stamps) + "\n" + StagePrompt.examples + "\n" + ScreenNote.taught.joined(separator: ", ")
        XCTAssertLessThanOrEqual(all.split(whereSeparator: \.isWhitespace).count, StagePrompt.mostWords)
    }

    func testEveryOtherWordLeadsToOneDrawing() {
        let words = StampBook.others.values.flatMap { $0 }
        XCTAssertEqual(words.count, Set(words).count, "a word stands for two drawings")
        XCTAssertTrue(Set(words).isDisjoint(with: StampBook.drawings.keys))
        for name in StampBook.others.keys { XCTAssertNotNil(StampBook.drawings[name], name) }
        for name in words + ["servers", "boxes", "houses", "cells"] { XCTAssertNotNil(StampBook.stamp(named: name), name) }
        XCTAssertNil(StampBook.stamp(named: "unicorn"))
    }

    func testEveryDrawingStaysInItsBox() throws {
        for (name, stamp) in StampBook.drawings {
            let scene = try scene(board("@put q stamp \(name) 5,3 2"))
            let (ink, height) = (bounds(try scene.ink("q")), 2 * scene.room.scale.height)
            let middle = scene.room.point(Spot(5, 3))
            let box = CGRect(x: middle.x - height * stamp.width / 200, y: middle.y - height / 2, width: height * stamp.width / 100, height: height)
            XCTAssertTrue(box.insetBy(dx: -4, dy: -4).contains(ink), "\(name) leaves its box: \(ink) in \(box)")
            XCTAssertGreaterThan(ink.height, height * 0.8, "\(name) is much smaller than its size says")
            XCTAssertGreaterThan(ink.width, box.width * 0.8, "\(name) is much narrower than its box")
        }
    }

    func testTheNameStandsUnderTheDrawing() throws {
        let scene = try scene(board("@put q stamp server 5,3 2 \"Web server\""))
        let (ink, name) = (bounds(try scene.ink("q")), try scene.name("q"))
        XCTAssertEqual(name.midX, scene.room.point(Spot(5, 3)).x, accuracy: 0.5)
        XCTAssertGreaterThan(name.minY, ink.maxY)
        XCTAssertLessThan(name.minY, ink.maxY + 12)
    }

    func testAnUnknownOneIsABoxWithItsWord() throws {
        let scene = try scene(board("@put q stamp unicorn 5,3 1\n@put r stamp unicorn 2,3 1 \"A very long name\""))
        let named = try scene.name("r")
        XCTAssertTrue(bounds(try scene.ink("r")).insetBy(dx: 6, dy: 2).contains(named), "its name does not fit into its box")
        XCTAssertEqual(try scene.ink("q").count, try scene.ink("r").count + 1, "the word itself")
    }

    func testColorsAndFaintness() throws {
        let scene = try scene(board("@put q stamp house 2,3 2\n@put r stamp house 5,3 2 sage\n@put s stamp house 8,3 2 faint"))
        let theme = CanvasTheme.light
        XCTAssertTrue(try scene.ink("q").contains { $0.color == theme.coral.tint })
        XCTAssertTrue(try scene.ink("r").contains { $0.color == theme.sage.tint })
        XCTAssertFalse(try scene.ink("s").contains { $0.color == theme.ink })
    }

    /// Whatever is behind a drawing does not show through it.
    func testCoversWhatIsBehindIt() throws {
        let scene = try scene(board("@put l line 1,3 9,3\n@put q stamp server 5,3 2"))
        XCTAssertTrue(try scene.ink("q").allSatisfy { $0.opacity == 1 && $0.color.alpha == 1 })
    }

    func testTurnsWithItsStep() throws {
        let scene = try scene(board("@put q stamp rocket 5,3 2\n@move turn q 90"))
        let (start, end) = (scene.marks(at: 0), scene.marks(at: scene.length))
        XCTAssertGreaterThan(bounds(end).height, bounds(end).width)
        XCTAssertGreaterThan(bounds(Array(start.suffix(try scene.ink("q").count))).width, 100)
    }

    func testBracesPointWhereTheySay() throws {
        for (name, way) in Brace.ways {
            let scene = try scene(board("@put q stamp \(name) 5,3 3 \"three\""))
            let (ink, middle, label) = (bounds(try scene.ink("q")), scene.room.point(Spot(5, 3)), try scene.name("q"))
            XCTAssertEqual(max(ink.width, ink.height), 3 * scene.room.scale.height, accuracy: 5, name)
            XCTAssertGreaterThan((label.midX - middle.x) * way.dx + (label.midY - middle.y) * way.dy, 12, name)
            XCTAssertFalse(ink.intersects(label), name)
        }
    }
}
