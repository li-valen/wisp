import WispCanvas
import XCTest
@testable import WispVisuals

final class StagePromptTests: XCTestCase {
    private let motions = ["run h 2", "apply T", "turn s A 90", "flip s A B", "slide P 0,0", "morph g f", "trace f", "show A B"]

    private func words(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    /// The owner's limit, with the five words about notes on a screen. Every word here makes every answer slower.
    func testStaysShort() {
        XCTAssertLessThanOrEqual(words(StagePrompt.rules) + words(StagePrompt.examples) + 5, StagePrompt.mostWords)
        // Formulas have no blanks, and are read letter by letter all the same.
        XCTAssertLessThanOrEqual(StagePrompt.rules.count + StagePrompt.examples.count, StagePrompt.mostLetters)
        XCTAssertLessThan(words(StagePrompt.request(for: Stage(kind: .plot))), 260)
    }

    func testTheExampleCanBeDrawnAndPlayed() throws {
        let reel = try reel(StagePrompt.examples.split(separator: "\n").dropFirst().joined(separator: "\n"))
        XCTAssertEqual(MotionChoice(BoardMotion(reel), .arrived, setting: .automatic, reducesMotion: false), .play)
        XCTAssertGreaterThan(reel.beats[0].step.cue, .start, "the step stands behind the first sentence")
        XCTAssertEqual(reel.movers, ["h", "Q", "m", "l"], "what the still picture explains itself with stays")
        // Something is heard before the first line is drawn.
        let lines = StagePrompt.examples.split(separator: "\n").dropFirst()
        XCTAssertFalse(try XCTUnwrap(lines.first).hasPrefix("@"))
    }

    /// Pictures in one word are only taught to whoever asks about such things.
    func testHintsAtGroupsAndSpace() throws {
        for question in ["Is this subgroup normal?", "What are the cosets of H", "Show me the symmetries of a square", "Is S_3 abelian?"] {
            XCTAssertTrue(try XCTUnwrap(StagePrompt.hint(for: question), question).contains("d4/r2"), question)
        }
        for question in ["Why is the projection the closest point?", "Draw two planes in 3D"] { XCTAssertTrue(try XCTUnwrap(StagePrompt.hint(for: question), question).contains("space:["), question) }
        for question in ["What is a derivative?", "How does a server work", "Explain this email", "What time is it", "Write a proof that the kernel is a subspace"] { XCTAssertNil(StagePrompt.hint(for: question), question) }
        // Whatever it shows can be drawn.
        let words = try XCTUnwrap(StagePrompt.hint(for: "groups in space")).split { " ,\n".contains($0) }.map(String.init)
        for word in ["d4", "d4/r2", "z12/4", "s4/v4", "s\\d4", "q8", "v4", "s3"] {
            XCTAssertTrue(words.contains(word), word)
            XCTAssertEqual(WrittenWord(word), .group)
        }
    }

    /// Every shape in the list is what it says it is.
    func testEveryShapeIsReadAsItIsCalled() throws {
        let lines = StagePrompt.rules.split(separator: "\n")
        let kinds = try XCTUnwrap(lines.first { $0.contains(" (curve),") })
        let forms = try kinds.components(separatedBy: ", ").map { entry -> String in
            let (what, name) = (entry.split(separator: " ").dropLast().joined(separator: " "), (entry.split(separator: " ").last ?? "").filter(\.isLetter))
            let reel = try reel("@board plot \"A\" 0..1 0..1\n@put h 1\n@put f x\n@put q \(what)")
            let part = StageScene(reel, painters: []).parts.first { $0.id == "q" }
            let form = try XCTUnwrap(reel.still.figure("q")?.form, what)
            switch (form, name) {
            case (.number, "number"), (.contour, "equation"), (.field, "field"): return ""
            default: return part?.text == "the \(name) q" ? "" : entry
            }
        }
        XCTAssertEqual(forms, Array(repeating: "", count: 7))
    }

    func testTeachesEveryWord() throws {
        let rules = StagePrompt.rules, request = StagePrompt.request(for: Stage(kind: .plot))
        let taught = ["arrow", "line", "path", "polygon", "blob", "circle", "angle", "area", "bars", "text", "matrix", "span", "stamp", "gone", "dashed", "faint", "play", "sum("]
            + StageKind.allCases.map(\.rawValue) + Tint.allCases.filter { $0 != .ink }.map(\.rawValue)
        for word in taught { XCTAssertTrue(rules.contains(word), word) }
        for word in ["slow", "fast", "with", "caption"] { XCTAssertTrue(request.contains(word), word) }
        for motion in motions {
            XCTAssertTrue(request.contains("@move " + motion), motion)
            XCTAssertNoThrow(try StageLine.command(in: "@move " + motion), motion)
        }
        let short = try XCTUnwrap(rules.split(separator: "\n").first { $0.hasPrefix("@move ") }).dropFirst("@move ".count)
        for motion in short.components(separatedBy: ", ") { XCTAssertNoThrow(try StageLine.command(in: "@move " + motion), motion) }
    }

    /// Asked with other words, a real Claude had half of its numbers run the wrong way, and a picture that should move stood still in 8 of 30 answers.
    func testSaysWhichEndOfAMovementIsWhich() throws {
        for rule in ["If something grows, shifts, turns or closes in", "say where it starts", "@put the last value", "run h 2 (starts at 2)"] { XCTAssertTrue(StagePrompt.rules.contains(rule), rule) }
        let reel = try reel(StagePrompt.examples.split(separator: "\n").dropFirst().joined(separator: "\n"))
        func gap(_ time: Double) -> Double? { if case let .number(value)? = reel.frame(at: time).figure("h")?.form { value } else { nil } }
        XCTAssertEqual(try XCTUnwrap(gap(0)), 1.5, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(gap(reel.length)), 0.01, accuracy: 1e-9)
    }

    /// The rule of CONTRACT.md: only the instructions for the hands may name the lines that act on the Mac.
    func testNeverNamesTheLinesThatAct() {
        let all = StagePrompt.rules + StagePrompt.examples + StagePrompt.request(for: Stage(kind: .grid))
        XCTAssertFalse(all.contains("@do"))
    }

    func testAsksForStepsWithTheStage() throws {
        let request = StagePrompt.request(for: try stage("@board grid \"A\" 0..1 0..1 offer\n@put u arrow 1,1"))
        XCTAssertTrue(request.contains("@put u arrow 1,1"))
    }
}
