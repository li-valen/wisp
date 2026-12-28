import XCTest
@testable import WispCore

final class RareWordsTests: XCTestCase {
    /// macOS leaves out what is more than a hundred.
    func testThereIsRoomForTheNamesOfBoards() {
        XCTAssertLessThanOrEqual(RareWords.expected(with: []).count, 80)
        let all = RareWords.expected(with: ["Login flow", "Login flow", "", "$\\ker T$", "nullity", String(repeating: "long ", count: 20)] + (1 ... 60).map { "Board \($0)" })
        XCTAssertEqual(all.count, RareWords.most)
        XCTAssertEqual(Set(all).count, all.count, "each once")
        XCTAssertEqual(all.filter { $0 == "Login flow" || $0 == "Board 1" }, ["Login flow", "Board 1"], "the most likely first")
        XCTAssertFalse(all.contains { $0.contains("$") || $0.count > 40 })
        for word in ["Wisp", "nullity", "coset", "LaTeX"] { XCTAssertTrue(all.contains(word), word) }
    }
}
