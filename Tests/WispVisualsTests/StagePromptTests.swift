import WispCanvas
import XCTest
@testable import WispVisuals

final class StagePromptTests: XCTestCase {
    /// As many names as there is room for.
    private let stamps = ["tree", "sun", "house", "person", "car", "book", "ball"]
    private let motions = ["run h 2", "apply T", "turn s A 90", "flip s A B", "slide P 0,0", "morph g f", "trace f", "show A B"]

    private func words(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    /// The owner's limit. Every word here makes every answer slower.
    func testStaysShort() {
        XCTAssertLessThanOrEqual(words(StagePrompt.rules(stamps: stamps)) + words(StagePrompt.examples), StagePrompt.mostWords)
        XCTAssertLessThan(words(StagePrompt.request(for: Stage(kind: .plot))), 250)
    }

    func testTheExampleCanBeDrawnAndPlayed() throws {
        let reel = try reel(StagePrompt.examples.split(separator: "\n").dropFirst().joined(separator: "\n"))
        XCTAssertEqual(MotionChoice(BoardMotion(reel), .arrived, setting: .automatic, reducesMotion: false), .play)
        XCTAssertGreaterThan(reel.beats[0].step.cue, .start, "the step stands behind the first sentence")
        XCTAssertEqual(reel.movers, ["h", "m", "l"], "what the still picture explains itself with stays")
    }

    /// Every shape in the list is what it says it is.
    func testEveryShapeIsReadAsItIsCalled() throws {
        let lines = StagePrompt.rules(stamps: stamps).split(separator: "\n")
        let kinds = try XCTUnwrap(lines.first { $0.contains(" curve,") })
        let forms = try kinds.components(separatedBy: ", ").map { entry -> String in
            let (what, name) = (entry.split(separator: " ").dropLast().joined(separator: " "), entry.split(separator: " ").last ?? "")
            let reel = try reel("@board plot \"A\" 0..1 0..1\n@put h 1\n@put f x\n@put q \(what)")
            let part = StageScene(reel, painters: []).parts.first { $0.id == "q" }
            let form = try XCTUnwrap(reel.still.figure("q")?.form, what)
            switch (form, name) {
            case (.number, "number"), (.contour, "equation"), (.field, "field"): return ""
            default: return part?.text == "the \(name) q" ? "" : entry
            }
        }
        XCTAssertEqual(forms, Array(repeating: "", count: 6))
    }

    func testTeachesEveryWord() throws {
        let rules = StagePrompt.rules(stamps: stamps), request = StagePrompt.request(for: Stage(kind: .plot))
        let taught = ["arrow", "line", "path", "polygon", "blob", "circle", "angle", "area", "bars", "text", "matrix", "span", "stamp", "gone", "dashed", "faint", "play", "offer", "sum("]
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

    /// The rule of CONTRACT.md: only the instructions for the hands may name the lines that act on the Mac.
    func testNeverNamesTheLinesThatAct() {
        let all = StagePrompt.rules(stamps: stamps) + StagePrompt.examples + StagePrompt.request(for: Stage(kind: .grid))
        XCTAssertFalse(all.contains("@do"))
    }

    func testAsksForStepsWithTheStage() throws {
        let request = StagePrompt.request(for: try stage("@board grid \"A\" 0..1 0..1 offer\n@put u arrow 1,1"))
        XCTAssertTrue(request.contains("@put u arrow 1,1"))
    }
}
