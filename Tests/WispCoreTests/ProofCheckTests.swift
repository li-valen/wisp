import XCTest
@testable import WispCore

final class ProofCheckTests: XCTestCase {
    private let start = ContinuousClock.now

    private func check(_ question: String, after open: ProofCheck? = nil, minutes: Double = 0) -> ProofCheck? {
        ProofCheck.following(open, question: question, at: start + .seconds(minutes * 60))
    }

    func testACheckRemembersWhatItNamed() throws {
        let first = try XCTUnwrap(check("Check my proof"))
        XCTAssertEqual(first.request, .start)
        XCTAssertEqual(first.named, [])
        let answered = first.answered("The sum is not shown to be direct.", at: start)
        let next = try XCTUnwrap(check("Next gap", after: answered))
        XCTAssertEqual(next.request, .next)
        XCTAssertEqual(next.named, ["The sum is not shown to be direct."])
        let again = try XCTUnwrap(check("I fixed it", after: next.answered("Zero is left out.", at: start)))
        XCTAssertEqual(again.request, .again)
        XCTAssertEqual(again.named, ["The sum is not shown to be direct.", "Zero is left out."])
    }

    func testAHintIsNotAGap() throws {
        let open = try XCTUnwrap(check("Check my proof")).answered("Zero is left out.", at: start)
        let fix = try XCTUnwrap(check("How do I fix it?", after: open)).answered("What does the map do to zero?", at: start)
        XCTAssertEqual(fix.named, ["Zero is left out."])
    }

    func testAnyOtherQuestionEndsIt() throws {
        let open = try XCTUnwrap(check("Check my proof"))
        XCTAssertNil(check("Who won the match?", after: open))
        XCTAssertNil(check("Next gap"), "Nothing is open")
    }

    func testANewCheckStartsWithNothingNamed() throws {
        let open = try XCTUnwrap(check("Check my proof")).answered("Zero is left out.", at: start)
        XCTAssertEqual(check("Check this proof", after: open)?.named, [])
    }

    func testItEndsAfterFifteenMinutesWithoutAWord() throws {
        let open = try XCTUnwrap(check("Check my proof")).answered("Zero is left out.", at: start + .seconds(60))
        XCTAssertNotNil(check("Next gap", after: open, minutes: 15.9), "Counted from the last answer")
        XCTAssertNil(check("Next gap", after: open, minutes: 16.1))
        XCTAssertEqual(check("Check my proof", after: open, minutes: 16.1)?.named, [])
    }

    func testWhatItKeepsIsShort() throws {
        var open = try XCTUnwrap(check("Check my proof"))
        for number in 1...20 { open = open.answered("\(number) " + String(repeating: "x", count: 5000), at: start) }
        XCTAssertEqual(open.named.count, ProofCheck.mostNamed)
        XCTAssertTrue(open.named.last?.hasPrefix("20 ") ?? false, "The newest ones stay")
        XCTAssertTrue(open.named.allSatisfy { $0.count <= ProofCheck.longestNamed + 1 })
    }
}
