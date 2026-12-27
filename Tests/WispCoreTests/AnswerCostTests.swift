import XCTest
@testable import WispCore

/// The line under the last answer.
final class AnswerCostTests: XCTestCase {
    private let english = Locale(identifier: "en_US")

    private func words(_ looks: TokenCount..., standIn: ClaudeModel? = nil) -> String? {
        AnswerCost(looks: looks, standIn: standIn).words(in: english)
    }

    func testTheLineIsShort() {
        let look = TokenCount(fresh: 1_020, kept: 5_900, written: 80, isWhole: true)
        XCTAssertEqual(words(look, look, look), "3 looks, 21,000 tokens")
        XCTAssertEqual(words(TokenCount(fresh: 6_212, written: 30, isWhole: true)), "1 look, 6,200 tokens")
    }

    func testRoundNumbers() {
        for (tokens, shown) in [(4, "4"), (437, "440"), (999, "1,000"), (6_249, "6,200"), (9_960, "10,000"), (21_499, "21,000"), (1_204_600, "1,205,000")] {
            XCTAssertEqual(words(TokenCount(fresh: tokens)), "1 look, \(shown) tokens", "\(tokens)")
        }
    }

    func testNothingIsClaimedWithoutCounts() {
        XCTAssertNil(words(TokenCount()))
        XCTAssertNil(words())
        XCTAssertNil(AnswerCost(looks: [TokenCount()]).details(in: english))
    }

    func testAModelThatSteppedInIsNamed() {
        XCTAssertEqual(words(TokenCount(fresh: 6_200), standIn: .haiku), "Fast answered. 1 look, 6,200 tokens")
        XCTAssertEqual(words(TokenCount(), standIn: .haiku), "Fast answered.")
    }

    func testTheDetailsAddUp() {
        let whole = TokenCount(fresh: 800, stored: 200, kept: 5_000, written: 100, isWhole: true)
        XCTAssertEqual(AnswerCost(looks: [whole, whole]).details(in: english), "Read 12,000 tokens, 10,000 of them kept from before. Wrote 200.")
        let stopped = TokenCount(fresh: 800, written: 3)
        XCTAssertEqual(AnswerCost(looks: [whole, stopped]).details(in: english), "Read 6,800 tokens, 5,000 of them kept from before. Wrote at least 103.")
        XCTAssertEqual(AnswerCost(looks: [stopped]).details(in: english), "Read 800 tokens. Wrote at least 3.")
    }
}
