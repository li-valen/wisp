import XCTest
@testable import WispHandsCore

final class PagePromptTests: XCTestCase {
    private func instructions(_ asks: Bool) -> String { HandsPrompt.instructions(asksBeforeRisky: asks, mark: .plain) }

    func testEveryWayToReadIsTaught() {
        for asks in [true, false] {
            let lines = instructions(asks).split(separator: "\n").filter { $0.hasPrefix("@do read") }.map { $0.replacingOccurrences(of: " T", with: " e12") }
            XCTAssertEqual(lines.flatMap { HandLine.pieces(in: $0, mark: .plain) }, [.read(.text), .read(.element(.element(ElementID(12))))])
            for part in ["page \"words\"", "a \"name\" or all", "for mere questions", "end the reply with it"] {
                XCTAssertTrue(instructions(asks).contains(part), part)
            }
        }
    }

    /// Sent with every question.
    func testItCostsAboutTwoLines() {
        let reading = instructions(true).components(separatedBy: "\n").filter { $0.contains("read page") || $0.contains("read html") || $0.hasPrefix("- read ") }
        XCTAssertLessThan(reading.joined().count, 330)
    }

    func testAfterReadingThereIsNoLineAboutSteps() {
        let turn = HandsTurn(number: 2, request: "", look: .withoutList([]), results: [StepResult(number: 1, status: .read("The page."))])
        XCTAssertEqual(HandsPrompt.message(for: turn), "The page.")
        XCTAssertEqual(HandsPrompt.record(of: turn, reply: "Yes.").message, "The page.", "whoever remembers nothing gets it again")
    }
}
