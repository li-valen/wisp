import XCTest
@testable import WispVisuals

/// Prints what the prompt and typical boards cost:  COST=1 swift test --filter PromptCost
final class PromptCost: XCTestCase {
    func testPrintsTheCost() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["COST"] != nil)
        let (rules, examples) = (StagePrompt.rules(stamps: []), StagePrompt.examples)
        for (name, text) in [("rules", rules), ("examples", examples)] {
            print("MEASURE \(name): \(text.split { $0 == " " || $0 == "\n" }.count) words, \(text.count) characters")
        }
        let lines = examples.split(separator: "\n").filter { $0.hasPrefix("@") }
        print("MEASURE a line of a stage: \(lines.map(\.count).reduce(0, +) / lines.count) characters on average, \(lines.count) lines in two boards")
    }
}
