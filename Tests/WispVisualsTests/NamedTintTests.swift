import WispCanvas
import XCTest
@testable import WispVisuals

/// What is called red is red, whatever ink Claude has written.
final class NamedTintTests: XCTestCase {
    private func thing(_ line: String) throws -> Thing { try XCTUnwrap(try stage("@board sketch \"A\"\n@put " + line).things.first, line) }

    func testAColorInALabelIsTheColorOfItsThing() throws {
        XCTAssertEqual(try thing("r arrow 0,0 1,1 \"red\" sage").tint, .red)
        XCTAssertEqual(try thing("r arrow 0,0 1,1 \"red\"").tint, .red)
        XCTAssertEqual(try thing("l line 0,0 1,1 \"Violet\" lilac dashed").look, Look(tint: .violet, isDashed: true))
        XCTAssertEqual(try thing("c circle 0,0 1 \"blue\"").tint, .blue)
        XCTAssertEqual(try thing("t text 1,2 \"green\"").tint, .green)
    }

    func testWordsBesideTheColor() {
        let painted: [(String, Tint)] = [
            ("red light", .red), ("Blue ray", .blue), ("violet (400 nm)", .violet), ("Red: 42°", .red), ("dark green", .green), ("grey", .gray), ("the yellow ball", .yellow), ("Indigo", .indigo),
        ]
        for (label, tint) in painted { XCTAssertEqual(Tint.named(in: label), tint, label) }
    }

    /// There the word is only a part of a name.
    func testNamesWithAColorInThemAreNotPainted() {
        let names = [
            "red-black tree", "red\u{2013}black tree", "Redwood", "green function", "Green's function", "Green\u{2019}s function", "black hole", "White House", "red giant", "Red Sea", "white blood cell",
            "greenhouse", "blue whale", "orange juice", "red and blue", "colored", "sage", "", "light", "$x$",
        ]
        for name in names { XCTAssertNil(Tint.named(in: name), name) }
    }

    func testAColorCanBeTheLastWordLikeTheFourInks() throws {
        XCTAssertEqual(try thing("u arrow 2,1 red").tint, .red)
        XCTAssertEqual(try thing("p polygon 0,0 1,0 1,1 \"land\" green dashed").look, Look(tint: .green, isDashed: true))
        XCTAssertEqual(try thing("c circle 0,0 2 blue,dashed").look, Look(tint: .blue, isDashed: true))
        XCTAssertEqual(try thing("f x^2 grey").tint, .gray)
        XCTAssertEqual(try thing("r arrow 0,0 1,1 \"velocity\" sage").tint, .sage)
    }

    /// Nothing but the word says where the arrow goes.
    func testADotCanBeCalledRed() throws {
        let things = try stage("@board sketch \"A\"\n@put red 1,2\n@put a arrow red\n@put h 1\n@put l line 0,0 red").things
        XCTAssertEqual(things.map { StageText.line($0) }, ["@put red 1,2", "@put a arrow red", "@put h 1", "@put l line 0,0 red"])
        XCTAssertEqual(things[1].look.tint, nil)
    }

    /// Claude hears of the color that is there, and a board from the shelf has it again.
    func testItIsWrittenDownAsItIsShown() throws {
        let first = try stage("@board sketch \"A\"\n@put r arrow 0,0 1,1 \"red\" sage\n@put f arrow 0,0 2,1 \"force\"")
        let lines = StageText.lines(of: first)
        XCTAssertTrue(lines.contains("@put r arrow 0,0 1,1 \"red\" red"), "\(lines)")
        XCTAssertEqual(try stage(lines.joined(separator: "\n")).things, first.things)
    }

    /// Nothing gets one of them by itself, so all other boards look as they did.
    func testOnlyTheFourInksGoAround() throws {
        let lines = (1 ... 6).map { "@put a\($0) arrow 0,0 \($0),1" }
        let tints = try stage("@board sketch \"A\"\n@put r arrow 0,0 1,1 \"red\"\n" + lines.joined(separator: "\n")).things.map(\.tint)
        XCTAssertEqual(tints, [.red, .coral, .sage, .lilac, .apricot, .coral, .sage])
    }

    // MARK: - The shades

    func testEveryColorCanBeReadOnThePaper() throws {
        let paper = CanvasTheme.light.paper
        for tint in Tint.named {
            let ink = try XCTUnwrap(NamedInk(tint), tint.rawValue)
            XCTAssertGreaterThanOrEqual(ink.marker.ink.contrast(with: paper), 4.5, tint.rawValue)
            XCTAssertGreaterThanOrEqual(ink.line.contrast(with: paper), 3, tint.rawValue)
            XCTAssertGreaterThanOrEqual(ink.marker.ink.contrast(with: ink.marker.tint.opacity(0.32).over(paper)), 4.5, "\(tint.rawValue) in its own wash")
        }
        for tint in Tint.inks { XCTAssertNil(NamedInk(tint), "the paper has its own") }
        XCTAssertEqual(Set(Tint.named + Tint.inks), Set(Tint.allCases))
    }
}
