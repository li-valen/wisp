import XCTest
@testable import WispLinear

final class PermutationTests: XCTestCase {
    private func word(_ text: String) -> Permutation? { CycleWord(text)?.product }

    /// The one on the right comes first, as in f(g(x)).
    func testMultipliesFromRightToLeft() {
        XCTAssertEqual(word("(1,2)(2,3)"), word("(1,2,3)"))
        XCTAssertEqual(word("(2,3)(1,2)"), word("(1,3,2)"))
        XCTAssertEqual(word("(1,2,3)")?.images, [1, 2, 0])
        XCTAssertEqual(word("(1,2)(2,3)(1,2)"), word("(1,3)"))
    }

    func testReadsCyclesTheWayPeopleWriteThem() {
        XCTAssertEqual(CycleWord("(123)(45)")?.factors, CycleWord("(1,2,3)(4,5)")?.factors)
        XCTAssertEqual(CycleWord("(1,2)(4)")?.product.images, [1, 0, 2, 3])
        for wrong in ["", "()", "(1)", "(1,1)", "(0,2)", "(1,2", "1,2", "(1,12)", "(a,b)", "house"] { XCTAssertNil(CycleWord(wrong), wrong) }
    }

    func testCyclesThatDoNotMeetAreOneStep() {
        XCTAssertEqual(CycleWord("(1,2,3)(4,5)")?.steps.count, 1)
        XCTAssertEqual(CycleWord("(1,2)(2,3)")?.steps.map { $0.cycles }, [[[1, 2]], [[0, 1]]])
    }

    func testNamesACycleFromItsSmallestElement() {
        XCTAssertEqual(word("(3,1,2)(5,4)")?.name, "(1 2 3)(4 5)")
        XCTAssertEqual(Permutation.identity(4).name, "e")
        XCTAssertEqual(word("(1,2,3)")?.isEven, true)
        XCTAssertEqual(word("(1,2,3,4)")?.isEven, false)
    }

    func testAnInverseUndoesIt() {
        for element in FiniteGroup(.symmetric(4)).elements { XCTAssertEqual(element.after(element.inverse), .identity(4)) }
    }
}
