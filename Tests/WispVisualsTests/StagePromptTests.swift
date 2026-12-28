import XCTest
@testable import WispVisuals

final class StagePromptTests: XCTestCase {
    func testEveryExampleCanBeDrawnAndPlayed() throws {
        let answers = StagePrompt.examples.components(separatedBy: "\n\n")
        XCTAssertEqual(answers.count, 2)
        for answer in answers {
            let reel = try reel(answer.split(separator: "\n").dropFirst().joined(separator: "\n"))
            XCTAssertEqual(MotionChoice(BoardMotion(reel), .arrived, setting: .automatic, reducesMotion: false), .play)
            XCTAssertGreaterThan(reel.beats[0].step.cue, .start, "the step stands behind the first sentence")
        }
    }

    /// Nothing is taught that does not work, and nothing works that is not taught.
    func testTeachesEveryWord() throws {
        let rules = StagePrompt.rules(stamps: ["sun"])
        let words = ["arrow", "line", "path", "polygon", "blob", "circle", "angle", "area", "bars", "text", "matrix", "span", "stamp", "gone", "dashed", "faint", "slow", "fast", "with",
                     "trace", "show", "slide", "turn", "flip", "run", "apply", "morph", "play", "offer", "sum(", "dot(", "det("]
        for word in words + StageKind.allCases.map(\.rawValue) + Tint.allCases.filter({ $0 != .ink }).map(\.rawValue) {
            XCTAssertTrue(rules.contains(word), word)
        }
        let lines = rules.components(separatedBy: "\n").flatMap { $0.components(separatedBy: ". ") }
        for line in lines where line.hasPrefix("@move ") {
            let command = line.split(separator: " ").prefix(while: { !["moves", "lets", "turns", "comes", "draws", "grows"].contains($0) }).joined(separator: " ")
            XCTAssertNoThrow(try StageLine.command(in: command), command)
        }
    }

    func testStaysShort() {
        let words = (StagePrompt.rules(stamps: []) + StagePrompt.examples).split { $0 == " " || $0 == "\n" }.count
        XCTAssertLessThan(words, 720)
    }

    func testAsksForStepsWithTheStage() throws {
        let request = StagePrompt.request(for: try stage("@board grid \"A\" 0..1 0..1 offer\n@put u arrow 1,1"))
        XCTAssertTrue(request.contains("@put u arrow 1,1") && request.contains("@move"))
    }
}
