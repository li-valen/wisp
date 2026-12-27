import XCTest
@testable import WispCore

final class ProofCheckTests: XCTestCase {
    private let start = ContinuousClock.now

    private func check(_ question: String, after open: ProofCheck? = nil, inApp app: Int32? = nil, minutes: Double = 0) -> ProofCheck? {
        ProofCheck.following(open, question: question, inApp: app, at: start + .seconds(minutes * 60))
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
        XCTAssertEqual(again.request, .changed)
        XCTAssertEqual(again.named, ["The sum is not shown to be direct.", "Zero is left out."])
    }

    func testAHintIsNotAGap() throws {
        let open = try XCTUnwrap(check("Check my proof")).answered("Zero is left out.", at: start)
        let fix = try XCTUnwrap(check("How do I fix it?", after: open)).answered("What does the map do to zero?", at: start)
        XCTAssertEqual(fix.named, ["Zero is left out."])
        let why = try XCTUnwrap(check("Why is that a gap?", after: fix)).answered("Because zero is a vector, too.", at: start)
        XCTAssertEqual(why.named, ["Zero is left out."])
        XCTAssertEqual(check("Next gap", after: why)?.request, .next, "The check is still open")
    }

    /// The person looked something up, and the mark is gone. That names nothing new, and nothing starts over.
    func testSeeingTheGapAgainKeepsWhatWasNamed() throws {
        let open = ["Zero is left out.", "A basis is missing."].reduce(try XCTUnwrap(check("Check my proof"))) { $0.answered($1, at: start) }
        let seen = try XCTUnwrap(check("Where's the gap?", after: open, inApp: 2))
        XCTAssertEqual(seen.request, .show)
        XCTAssertEqual(seen.answered("Here, in line two.", at: start).named, ["Zero is left out.", "A basis is missing."])
        XCTAssertEqual(check("Where's the gap?")?.request, .start)
        XCTAssertEqual(check("Where's the gap?", after: try XCTUnwrap(check("Check my proof")))?.request, .start, "Nothing was named yet")
    }

    /// The network was gone, or Claude had too much to do. Nothing was named, and nobody changed the proof.
    func testAfterACheckThatFailedItStartsAnew() throws {
        let failed = try XCTUnwrap(check("Check my proof"))
        for question in ["Try again", "Look again", "Check again", "Next gap", "How do I fix it?", "Why?", "I fixed it"] {
            XCTAssertEqual(check(question, after: failed)?.request, .start, question)
        }
    }

    func testTryAgainAsksOnceMoreForWhatFailed() throws {
        let open = try XCTUnwrap(check("Check my proof")).answered("Zero is left out.", at: start)
        let failed = try XCTUnwrap(check("Next gap", after: open))
        let retry = try XCTUnwrap(check("Try again", after: failed))
        XCTAssertEqual(retry.request, .next)
        XCTAssertEqual(retry.named, ["Zero is left out."])
        XCTAssertEqual(check("Try again", after: retry)?.request, .next, "It failed twice")
        XCTAssertEqual(check("Try again", after: retry.answered("A basis is missing.", at: start))?.request, .again)
        XCTAssertEqual(check("I fixed it", after: failed)?.request, .changed)
    }

    func testItKnowsWhetherItIsAboutAProof() throws {
        let work = try XCTUnwrap(check("Check my work")).answered("Zero is left out.", at: start)
        XCTAssertFalse(work.isAboutProof)
        XCTAssertEqual(check("Next gap", after: work)?.isAboutProof, false)
        let proof = try XCTUnwrap(check("Check my proof again", after: work)).answered("A basis is missing.", at: start)
        XCTAssertTrue(proof.isAboutProof)
        XCTAssertEqual(check("Next gap", after: proof)?.isAboutProof, true)
        XCTAssertEqual(check("Check my work", after: proof)?.isAboutProof, false, "That is a new check")
    }

    func testVagueWordsOnlyCountInTheAppThatWasChecked() throws {
        let open = try XCTUnwrap(check("Check my proof", inApp: 1)).answered("Zero is left out.", at: start)
        XCTAssertNotNil(check("What's next?", after: open, inApp: 1))
        XCTAssertNil(check("What's next?", after: open, inApp: 2))
        XCTAssertNotNil(check("What's next?", after: open, inApp: nil), "Typed into Wisp's own panel")
        let fixed = try XCTUnwrap(check("I fixed it", after: open, inApp: 2), "The source is often in another app than the page")
        XCTAssertNotNil(check("What's next?", after: fixed.answered("Closed.", at: start), inApp: 2), "The check has moved there")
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
