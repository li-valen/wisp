import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Circles beside the other things that Wisp knows: sentences it answers by itself, LaTeX, and planes.
@MainActor
final class TraceSeamTests: TraceTestCase {
    private static let old = "@board math \"Old\"\n@math \"a = b\"", new = "@board math \"New\"\n@math \"c = d\""

    /// "Copy this as LaTeX", while the pointer goes around something.
    private static let copyThis = SpokenScript(timedWords: [
        .init("Copy", 60 ... 160), .init("this", 170 ... 260), .init("as", 270 ... 340), .init("LaTeX", 350 ... 560),
    ])

    private func loop(_ box: CGRect) -> PointerMark { .loop(ScriptedPointer.Leg.around(box).line) }

    // MARK: Sentences for Wisp

    func testTheCircledBoardIsCopiedAndNotTheNewestOne() async throws {
        let pointer = ScriptedPointer([.around(try Self.draw(Self.old).ring(1.3))])
        let app = try app(pointer, hearing: Self.copyThis)
        try Self.draw(Self.old, on: app.drawings)
        try Self.draw(Self.new, on: app.drawings)
        try await sayAloud(app, pointer) { XCTAssertTrue(app.trail.hasMarks) }
        XCTAssertEqual(copied, "a = b")
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(app.trail.marks, [], "The circle goes, although there was no answer from Claude")
        XCTAssertFalse(app.trail.isFollowing)
        await app.shutdown()
    }

    /// An open board is not "this" while something else is circled. Claude reads it, and is told where it is.
    func testAFormulaThatWasCircledOnTheScreenIsReadByClaude() async throws {
        let pointer = ScriptedPointer([.around(CGRect(x: 1200, y: 100, width: 160, height: 60))])
        let app = try app(pointer, hearing: Self.copyThis)
        let board = try Self.draw(Self.old, on: app.drawings)
        XCTAssertFalse(board.frame.intersects(CGRect(x: 1200, y: 100, width: 160, height: 60)))
        StubAPI.answer = ["@board math \"LaTeX\"\n@math \"e = f\"\nThere it is."]
        try await askAloud(app, pointer)
        let parts = try XCTUnwrap(texts().last).components(separatedBy: "\n\n")
        XCTAssertEqual(parts.count, 4)
        XCTAssertTrue(parts[1].hasPrefix("While asking, the person marked"), parts[1])
        XCTAssertEqual(parts[2], LaTeXNote.markedRules)
        XCTAssertTrue(parts[3].hasPrefix("Copy this as LaTeX"), parts[3])
        XCTAssertEqual(copied, "e = f")
        await app.shutdown()
    }

    func testTheNotesHaveOneOrder() async throws {
        let app = try app(.still(at: .zero))
        let board = try Self.draw(Self.old)
        let (first, second) = (try Self.draw(Self.new), CGRect(x: 1200, y: 100, width: 160, height: 60))
        let traced = Traced([loop(board.ring(1.3)), loop(second)], on: [board])
        let question = "Give me the LaTeX for this"
        let prompt = app.prompt(for: question, board: "The open board", marked: traced, on: TwoDisplays.pictures())
        XCTAssertEqual(prompt.components(separatedBy: "\n\n"), [
            "The open board", try XCTUnwrap(traced.note(on: TwoDisplays.pictures())), LaTeXNote.markedRules, question,
        ])
        XCTAssertTrue(LaTeXNote.rules.hasPrefix("This asks for the LaTeX of the formula at the mouse pointer, or of the one it names. Start"))
        XCTAssertTrue(LaTeXNote.markedRules.hasPrefix("This asks for the LaTeX of what was marked, or of the one it names. Start"))
        XCTAssertFalse(Traced([loop(first.ring(1.3))], on: [first]).isOnScreen)
        await app.shutdown()
    }

    // MARK: Planes

    private static let plane = "@board plane \"What it does\"\n@vector 1 2 \"v\"\n@vector -1 1\n@matrix 2 1 1 3"

    /// Claude sent four numbers. The rest is what Wisp worked out, so it is named in words.
    func testWhatIsOnAPlaneHasNames() throws {
        let board = try Self.draw(Self.plane)
        let names = Dictionary(uniqueKeysWithValues: board.laidOut.parts.map { ($0.id, $0.text) })
        for (id, name) in [
            "matrix": "the matrix", "determinant": "the determinant", "trace": "the trace", "eigenvalues": "the eigenvalues",
            "basis0": "the image of (1, 0)", "basis1": "the image of (0, 1)", "area": "the image of the unit square",
            "vector v": "the vector \"v\"", "image v": "the image of the vector \"v\"", "image -1 1": "the image of the vector (-1, 1)",
        ] { XCTAssertEqual(names[id], name) }
        XCTAssertTrue(names["line0"]?.hasPrefix("the eigenline for ") ?? false, names["line0"] ?? "none")
        XCTAssertNil(names["basis0-start"], "It is gone when the plane is still")
        let flat = try Self.draw("@board plane \"Flat\"\n@matrix 1 1 1 1")
        XCTAssertTrue(flat.laidOut.parts.contains { $0.text == "the line of the kernel" })
        let turn = try Self.draw("@board plane \"Turn\"\n@matrix 0 -1 1 0")
        XCTAssertTrue(turn.laidOut.parts.contains { $0.text == "No line stays put." })
    }

    func testACircleOnAPlaneSaysWhatIsInIt() throws {
        let board = try Self.draw(Self.plane)
        for (id, words) in [("determinant", "the determinant"), ("eigenvalues", "the eigenvalues"), ("area", "the image of the unit square")] {
            let area = try board.area(of: id)
            let note = try XCTUnwrap(Traced([loop(area.insetBy(dx: -4, dy: -3))], on: [board]).note(on: []))
            XCTAssertTrue(note.contains("1. on the board \"What it does\": \(words)"), note)
        }
        let whole = try XCTUnwrap(Traced([loop(board.ring(1.45))], on: [board]).note(on: []))
        XCTAssertTrue(whole.contains("1. all of the board \"What it does\"\n"), whole)
        let trace = try board.area(of: "trace")
        XCTAssertEqual(board.parts(in: .scrub(from: trace.minX, to: trace.maxX, y: trace.minY - 5)).map(\.id), ["trace"], "Underlined")
    }
}
