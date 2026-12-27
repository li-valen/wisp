import XCTest
@testable import WispCore

final class ContinuedConversationTests: XCTestCase {
    private let first = Conversation().adding(Exchange(user: "Which space?", assistant: "Polynomials."))
        .adding(Exchange(user: "How?", assistant: "Look at zero."))

    func testWhatIsToldLaterBelongsToTheAnswerItContinues() {
        let more = first.continuing("How?", with: "It stays.").continuing("How?", with: "So does the sum.")
        XCTAssertEqual(more.exchanges.map(\.assistant), ["Polynomials.", "Look at zero. It stays. So does the sum."])
        XCTAssertEqual(more.exchanges.map(\.user), ["Which space?", "How?"])
        XCTAssertEqual(first.exchanges.last?.assistant, "Look at zero.", "The old value stays as it was")
    }

    /// The first part of an answer can be missing, when it was stopped before a word of it was said.
    func testItNeverEndsUpInAnotherAnswer() {
        let more = first.continuing("Why?", with: "It stays.")
        XCTAssertEqual(more.exchanges.map(\.assistant), ["Polynomials.", "Look at zero.", "It stays."])
    }

    func testAnAnswerThatWasTakenBackIsGone() {
        XCTAssertEqual(first.withdrawing("How?").exchanges.map(\.user), ["Which space?"])
        XCTAssertEqual(first.withdrawing("Why?"), first)
        XCTAssertEqual(Conversation().withdrawing("Why?"), Conversation())
    }
}
