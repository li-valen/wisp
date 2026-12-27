import XCTest
@testable import WispCore

/// Which questions ask for a check of a proof. All others must stay as they are.
final class ProofWordsTests: XCTestCase {
    static let checks = [
        "Check my proof",
        "check this proof.",
        "Is this proof right?",
        "Is my argument correct?",
        "Where does this go wrong?",
        "Find the gap",
        "Can you check my solution?",
        "Could you please check this argument for me?",
        "Check my work",
        "Is my solution right?",
        "Does this proof hold up?",
        "Is there a gap in my proof?",
        "What\u{2019}s wrong with my argument?",
        "Where does my proof go wrong?",
        "Check my linear algebra proof, please.",
        "Is my proof of the spectral theorem correct?",
        "Find the mistake in this solution",
        "Does my argument make sense?",
        "Tell me if this proof is valid.",
        "Hey Wisp, double-check the proof on my screen",
    ]

    static let others = [
        "Prove this for me",
        "What does this proof show?",
        "Check my email",
        "Write a proof that the kernel is a subspace",
        "How does this proof work?",
        "Explain this argument to me",
        "Check my work email",
        "Check whether the printer is on",
        "Is there a shorter proof?",
        "What is a proof by induction?",
        "Where does this go?",
        "Is this the right button?",
        "Show me the solution",
        "Check the command line arguments",
        "Did I get any mail from work?",
        "How do I check my proof in Lean?",
        "Find the gap between these two numbers",
        "What is wrong with my wifi?",
        "Is the proof of theorem two hard?",
        "Which hypothesis does the argument use?",
    ]

    func testTwentyQuestionsStartACheckAndTwentyDoNot() {
        XCTAssertEqual([Self.checks.count, Self.others.count], [20, 20])
        for question in Self.checks { XCTAssertEqual(ProofWords.request(in: question, isOpen: false), .start, question) }
        for question in Self.others { XCTAssertNil(ProofWords.request(in: question, isOpen: false), question) }
        for question in Self.others { XCTAssertNil(ProofWords.request(in: question, isOpen: true), question) }
    }

    func testMoreWaysToAsk() {
        let checks = [
            "Is this a valid proof?", "Did I prove this correctly?", "Where did I go wrong?", "Verify my proof", "Review my solution",
            "Why don't you check my proof?", "check if my proof is right", "Are there any holes in this argument?",
            "Is the argument in this proof sound?", "Check my whole proof again", "Where's the gap?", "Check these proofs",
            "Does this argument really work?", "Look over my proof", "I want you to check my induction proof and be strict",
        ]
        for question in checks { XCTAssertEqual(ProofWords.request(in: question, isOpen: false), .start, question) }
        let others = [
            "", "  ", "?!", "proof", "Check the proof of concept", "Check my proof of address", "Check the box for work", "Check my solution manual",
            "Don't check my proof, just read it", "Is this work in progress?", "Check that the settings work", "What time does work start?",
            "Check my calendar after work", "Is the solution hot?", "Find the gap setting", "What went wrong with the build?",
            "Check the first argument of this function", "How to check my work", "Is this right?", "Does this work?",
        ]
        for question in others { XCTAssertNil(ProofWords.request(in: question, isOpen: false), question) }
    }

    func testFollowUpsOnlyCountWhileACheckIsOpen() {
        let followUps: [(String, ProofRequest)] = [
            ("Next gap", .next), ("next one", .next), ("Anything else?", .next), ("Okay, what's the next gap?", .next),
            ("Is there anything else wrong?", .next), ("Any other gaps?", .next), ("Go on", .next), ("Are there more gaps in my proof?", .next),
            ("Check again", .again), ("I fixed it", .again), ("I've fixed it, check it again please", .again), ("Okay I fixed that check again", .again),
            ("Check my proof again", .again), ("How about now?", .again), ("Is it right now?", .again), ("I fixed it. What's the next gap?", .again),
            ("How do I fix it?", .fix), ("how can I close the gap", .fix), ("Give me a hint", .fix), ("Fix it for me", .fix),
        ]
        for (question, request) in followUps {
            XCTAssertEqual(ProofWords.request(in: question, isOpen: true), request, question)
            XCTAssertNil(ProofWords.request(in: question.replacing("my proof", with: "it"), isOpen: false), question)
        }
    }

    func testAFollowUpWithSomethingElseInItIsAnotherQuestion() {
        for question in [
            "What is next on my calendar?", "I fixed it, how do I share this file?", "How do I fix the printer?", "Check my email again",
            "Anything else on the menu?", "The next slide, please", "Why is that a gap?", "Okay", "Thanks",
        ] { XCTAssertNil(ProofWords.request(in: question, isOpen: true), question) }
    }

    func testAskingForACheckWhileOneIsOpenStartsOver() {
        XCTAssertEqual(ProofWords.request(in: "Check my proof", isOpen: true), .start)
        XCTAssertEqual(ProofWords.request(in: "Is this other proof right?", isOpen: true), .start)
    }

    /// Someone may talk for a minute. The words are looked at on the main thread.
    func testALongQuestionIsReadQuickly() {
        let long = String(repeating: "okay so now the next one and then again please is it right ", count: 200)
        let started = ContinuousClock.now
        XCTAssertNil(ProofWords.request(in: long + "weather", isOpen: true))
        XCTAssertLessThan(started.duration(to: .now), .milliseconds(100))
    }
}
