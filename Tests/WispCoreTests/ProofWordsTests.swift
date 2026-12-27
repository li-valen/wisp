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
            "Do you think my proof is correct?", "Would you say this argument holds?", "Is my solution to problem three correct?",
            "Can you look at my proof and check it?", "Check that my argument works", "Check my work is right", "Proofread my proof",
        ]
        for question in checks { XCTAssertEqual(ProofWords.request(in: question, isOpen: false), .start, question) }
        let others = [
            "", "  ", "?!", "proof", "Check the proof of concept", "Check my proof of address", "Check the box for work",
            "Check my solution manual",
            "Don't check my proof, just read it", "Is this work in progress?", "Check that the settings work",
            "What time does work start?",
            "Check my calendar after work", "Is the solution hot?", "Find the gap setting", "What went wrong with the build?",
            "Check the first argument of this function", "How to check my work", "Is this right?", "Does this work?",
            "Why is this proof right?", "Why does this argument work?", "Check the proof is attached",
            "Check whether this argument is optional",
            "I already checked my proof, what's the weather?", "Finish my proof", "Is this solution available in blue?",
            "Look at my proof and tell me which theorem it uses", "I think my proof is right, so what comes after it?",
        ]
        for question in others { XCTAssertNil(ProofWords.request(in: question, isOpen: false), question) }
    }

    /// People go on talking after "check my proof". What they add must not decide whether it is a check.
    func testMoreWordsAfterItChangeNothing() {
        for question in [
            "Check my proof quickly", "Can you check my proof real quick", "Check my proof, it's about nilpotent operators",
            "Please check my proof. It uses induction.", "Check my proof using induction",
            "Check my proof because I'm not sure about step two",
            "Check my proof, is it right?", "Check my proof, what am I missing", "Check my proof, tell me the first gap",
            "Check my proof it's from today's problem set", "Verify this proof is correct", "Can you look over this proof?",
            "Review this proof",
            "What's missing in my proof?", "Am I missing something in this proof?", "Am I missing a case in my proof?",
            "Is my proof missing anything?",
            "What is my proof missing?", "Where does my proof break down?", "Where does this argument fall apart?",
            "Does my solution look right?",
            "Does this proof seem correct to you?", "I finished my proof, can you check it?", "Here's my proof. Please check it.",
            "Is my proof of theorem 2.3, the one on the left, correct?", "Tell me whether my proof works",
            "I'm not sure if my proof is right",
            "My proof is on the screen, can you check it?", "Does this proof have any gaps?", "Did I miss something in my proof?",
            "Is my proof good?",
            "Look at my proof", "Check my work, please", "Check my work quickly", "Check my solution for problem two",
            "Check my solution. It uses induction.",
        ] { XCTAssertEqual(ProofWords.request(in: question, isOpen: false), .start, question) }
    }

    /// "Work", "solution" and "argument" are everyday words, and "proof" is one now and then.
    func testEverydayWordsDoNotStartACheck() {
        for question in [
            "Check the work on this pull request", "Is this work right for the deadline",
            "What are the problems with this solution for storing passwords?",
            "Are there errors in this argument to printf?", "How do I submit if my solution works?", "Find the hole",
            "Where is the hole?",
            "Does this solution work on Windows?", "If my proof is right, what comes next?", "Check the proof was uploaded",
            "Check that the proof compiles",
            "Open the proof assistant", "Check the proof environment in this file", "Can I check my proof in Lean?",
            "I tried to check my proof in Lean and it hangs",
            "Is the argument to this function right?", "Is this the correct solution manual?", "Did he check it?",
            "Is the proof missing on this page?", "Go through this proof with me", "Is the proof of this on the right page?",
            "Look at my proof, which theorem does it use?",
        ] { XCTAssertNil(ProofWords.request(in: question, isOpen: false), question) }
    }

    /// Only then is the selected text read.
    func testWhetherAQuestionNamesAProof() {
        for question in ["Check my proof", "Is the argument in this proof sound?", "Did I prove this correctly?", "Check these proofs"] {
            XCTAssertTrue(ProofWords.namesProof(question), question)
        }
        for question in [
            "Check my work", "What's the problem with this solution?", "Is my argument correct?", "Find the gap", "Where did I go wrong?",
            "Check my work, the proof of purchase is attached",
        ] { XCTAssertFalse(ProofWords.namesProof(question), question) }
    }

    /// Wisp drew it, so it is not the person's to be checked, and no picture shows it.
    func testAProofOnABoardOfWisp() {
        for question in ["Is the proof on this board right?", "Is the proof on the board complete?", "Check the argument on that board"] {
            for isPointing in [true, false] { XCTAssertTrue(ProofWords.meansBoard(question, isPointingAtOne: isPointing), question) }
        }
        for question in ["Is this proof complete?", "Does that argument hold?", "Is this solution right?", "Check this induction proof"] {
            XCTAssertTrue(ProofWords.meansBoard(question, isPointingAtOne: true), question)
            XCTAssertFalse(ProofWords.meansBoard(question, isPointingAtOne: false), question)
        }
        for question in ["Check my proof", "Is my proof on the board right?", "Check the proof on the whiteboard", "Find the gap", "Next gap"] {
            XCTAssertFalse(ProofWords.meansBoard(question, isPointingAtOne: true), question)
        }
    }

    private static let followUps: [(String, ProofRequest)] = [
        ("Next gap", .next), ("next one", .next), ("Anything else?", .next), ("Okay, what's the next gap?", .next),
        ("Is there anything else wrong?", .next), ("Any other gaps?", .next), ("Go on", .next),
        ("Are there more gaps in my proof?", .next),
        ("Are there any more?", .next), ("Go on to the next one", .next), ("Where is the next one?", .next),
        ("Is the rest right?", .next),
        ("Is that all?", .next), ("Is that the only gap?", .next), ("Is the rest of my proof okay?", .next), ("What's next?", .next),
        ("Continue", .next),
        ("I fixed it", .changed), ("I've fixed it, check it again please", .changed), ("Okay I fixed that check again", .changed),
        ("I fixed it. What's the next gap?", .changed), ("I added the missing case, check again", .changed),
        ("I added the missing hypothesis, check again", .changed), ("I added the base case", .changed),
        ("I changed the third line", .changed),
        ("I fixed the case where n is zero", .changed), ("I rewrote the last step and the first one", .changed),
        ("I fixed what you said", .changed),
        ("I fixed it, it was a typo", .changed), ("I've added that V is finite-dimensional. Is it right now?", .changed),
        ("I put in the base case", .changed),
        ("I think V is finite-dimensional by the second line of the proof, so check it again please", .again),
        ("Check again", .again), ("Look again", .again), ("Try again", .again), ("Is that right?", .again),
        ("Check my proof again", .again),
        ("How about now?", .again), ("Is it right now?", .again), ("Done, check it", .again), ("I disagree, look again", .again),
        ("I disagree", .again), ("That's not a gap", .again), ("Did I fix it?", .again), ("I think that step is fine", .again),
        ("Are you sure?", .again), ("Check the second step again", .again),
        ("How do I fix it?", .fix), ("how can I close the gap", .fix), ("Give me a hint", .fix), ("Fix it for me", .fix),
        ("Just fix it", .fix),
        ("Can I have a hint?", .fix), ("Give me the whole repair", .fix), ("What do I do about it?", .fix),
        ("What should I do about the gap?", .fix), ("How do I fix the base case?", .fix),
        ("Why is that a gap?", .why), ("Why doesn't that follow?", .why), ("Why?", .why), ("What do you mean?", .why),
        ("I don't get it", .why),
        ("Why does this step not follow?", .why), ("Okay, but why is that wrong?", .why), ("I don't see the problem", .why),
        ("Show me the gap again", .show), ("Can you mark it again?", .show), ("Where was the gap?", .show), ("Okay, show me the last gap", .show),
    ]

    func testFollowUpsOnlyCountWhileACheckIsOpen() {
        // By itself this asks for a check.
        XCTAssertEqual(ProofWords.request(in: "Where's the gap?", isOpen: true), .show)
        for question in ["Find the gap", "Where's the first gap?"] {
            XCTAssertEqual(ProofWords.request(in: question, isOpen: true), .start, question)
        }
        for (question, request) in Self.followUps {
            XCTAssertEqual(ProofWords.request(in: question, isOpen: true), request, question)
            XCTAssertNil(ProofWords.request(in: question.replacing("my proof", with: "it"), isOpen: false), question)
        }
    }

    func testAFollowUpWithSomethingElseInItIsAnotherQuestion() {
        for question in [
            "What is next on my calendar?", "I fixed it, how do I share this file?", "How do I fix the printer?", "Check my email again",
            "Anything else on the menu?", "The next slide, please", "Okay", "Thanks", "Just tell me the answer", "Tell me more",
            "Next question",
            "Where is it?", "What do I do now?", "What should I do here?", "What can I do?", "I changed my mind",
            "I fixed it how do I share this",
            "I fixed it, is the printer on?", "Why is my wifi slow?", "How do I check it?", "Don't check it again",
            "Check again for updates",
        ] { XCTAssertNil(ProofWords.request(in: question, isOpen: true), question) }
    }

    /// Somewhere else, words that fit anything on the screen are not about the proof. Those that name a gap or a change are.
    func testInAnotherAppOnlyClearWordsGoOn() {
        for question in [
            "What's next?", "Continue", "Go on", "Anything else?", "How do I fix it?", "Fix it for me", "Give me a hint",
            "Is that right?", "Why?",
            "What do you mean?", "Any other problems?", "Why doesn't this work?",
        ] {
            XCTAssertNotNil(ProofWords.request(in: question, isOpen: true), question)
            XCTAssertNil(ProofWords.request(in: question, isOpen: true, isElsewhere: true), question)
        }
        let clear: [(String, ProofRequest)] = [
            ("Next gap", .next), ("I fixed it", .changed), ("I fixed it. What's next?", .changed), ("Check again", .again),
            ("How do I close the gap?", .fix),
            ("Why is that a gap?", .why), ("How about now?", .again), ("Check my proof", .start),
        ]
        for (question, request) in clear {
            XCTAssertEqual(ProofWords.request(in: question, isOpen: true, isElsewhere: true), request, question)
        }
    }

    func testAskingForACheckWhileOneIsOpenStartsOver() {
        XCTAssertEqual(ProofWords.request(in: "Check my proof", isOpen: true), .start)
        XCTAssertEqual(ProofWords.request(in: "Is this other proof right?", isOpen: true), .start)
    }

    /// Wisp can close things. "Close this" by itself is about a window or a tab, also right after a check.
    func testCloseItIsNoRepair() {
        for question in ["Close it", "Close this", "Okay, close that, please", "Can you close it?", "Please close this for me"] {
            XCTAssertNil(ProofWords.request(in: question, isOpen: true), question)
        }
        for question in ["Close the gap", "How do I close it?", "Can you help me close that gap?", "Fix it for me"] {
            XCTAssertEqual(ProofWords.request(in: question, isOpen: true), .fix, question)
        }
    }

    /// After a check these can be about something else on the screen, so Claude may still do what is meant.
    func testWhatCanMeanSomethingElse() {
        for question in ["Fix it for me", "Continue", "Go on", "Why?", "What else?", "Correct it"] {
            XCTAssertTrue(ProofWords.mayMeanSomethingElse(question), question)
        }
        for question in ["Next gap", "I fixed it", "Check it again", "Fix the gap", "Check my proof", "Show me the gap", "Open Notes", ""] {
            XCTAssertFalse(ProofWords.mayMeanSomethingElse(question), question)
        }
    }

    /// Someone may talk for a minute. The words are looked at on the main thread.
    func testALongQuestionIsReadQuickly() {
        let long = String(repeating: "okay so now the next one and then again please is it right ", count: 15) + "weather"  // 196 words
        // As long as a follow-up can be, and it only turns out at the end that it is none.
        let almost = ["okay so now the next one and then again please is it right is that all go on weather",
                      "i fixed it and i added the case and i changed the step so i fixed it again can weather"]
        for question in [long] + almost + [String(repeating: "check if my proof of the theorem in the book ", count: 20)] {
            let started = ContinuousClock.now
            _ = ProofWords.request(in: question, isOpen: true)
            XCTAssertLessThan(started.duration(to: .now), .milliseconds(100), question)
        }
        XCTAssertNil(ProofWords.request(in: long, isOpen: true))
        for question in almost { XCTAssertNil(ProofWords.request(in: question, isOpen: true), question) }
    }
}
