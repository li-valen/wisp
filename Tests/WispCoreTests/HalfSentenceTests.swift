import XCTest
@testable import WispCore

/// While the person still talks: which sentences Wisp may turn out to answer by itself. Nothing may be asked early for those, and nearly
/// every other question should be.
final class HalfSentenceTests: XCTestCase {
    private let entries = [
        ShelfEntry(title: "Rank and nullity", kind: "math", date: .now, lines: ["@board math \"Rank and nullity\"", "@math \"\\ker T\" \"the kernel\""]),
        ShelfEntry(title: "Login flow", kind: "flow", date: .now, lines: ["@node a \"Open the app\""]),
        ShelfEntry(title: "Sales in March", kind: "chart", date: .now, lines: ["@bar \"eigenvalues\" 3"]),
    ]

    /// Every beginning of a sentence, and the sentence itself.
    private func beginnings(of sentence: String) -> [String] {
        let words = sentence.split(separator: " ")
        return (0 ... words.count).map { words.prefix($0).joined(separator: " ") }
    }

    // MARK: - Sentences that Wisp answers

    func testEveryBeginningOfAWishAboutTheVoiceIsNoticed() {
        for sentence in VoiceWordsTests.writing + VoiceWordsTests.talking {
            for soFar in beginnings(of: sentence) { XCTAssertTrue(VoiceWords.mayBecomeWish(soFar), soFar) }
        }
    }

    func testEveryBeginningOfAWishAboutThePaceIsNoticed() {
        for sentence in PaceWordsTests.slower + PaceWordsTests.faster + PaceWordsTests.again {
            for soFar in beginnings(of: sentence) { XCTAssertTrue(PaceWords.mayBecomeWish(soFar), soFar) }
        }
    }

    func testEveryBeginningOfAWishAboutCaptionsIsNoticed() {
        for sentence in CaptionWordsTests.on + CaptionWordsTests.off {
            for soFar in beginnings(of: sentence) { XCTAssertTrue(CaptionWords.mayBecomeWish(soFar), soFar) }
        }
    }

    func testEveryBeginningOfAWishForMoreIsNoticed() {
        for sentence in [
            "Another hint, please.", "Could you give me another hint, please?", "I'm still stuck", "Just tell me the solution", "Can you show me the answer?",
            "Just give me the answers!", "Turn hints first on", "Start tutor mode", "Turn off hints first.", "Um, I give up.", "Okay wisp could you give me one more hint",
        ] {
            XCTAssertNotNil(TutorWords.wish(in: sentence), sentence)
            for soFar in beginnings(of: sentence) { XCTAssertTrue(TutorWords.mayBecomeWish(soFar), soFar) }
        }
    }

    func testEveryBeginningOfASentenceForAGuideIsNoticed() {
        for sentence in GuideWordsTests.wishes.flatMap(\.1) {
            for soFar in beginnings(of: sentence) { XCTAssertTrue(GuideWords.mayBecomeWish(soFar), soFar) }
        }
        for soFar in ["What is on", "How do I export", "Next tab", "Open Notes", "Stop the music"] { XCTAssertFalse(GuideWords.mayBecomeWish(soFar), soFar) }
    }

    func testEveryBeginningOfASentenceForTheShelfIsNoticed() {
        for sentence in [
            "Show me all my boards", "Wisp, show me my boards please", "Can you open my boards?", "Open the board shelf", "Where are my boards?", "Show my board",
            "Bring back the rank nullity board", "Bring the rank-nullity board back, please.", "Could you reopen the login flow diagram?",
            "Hey Wisp, bring back my board about eigenvalues", "Bring back that chart of sales in March", "bring back rank nullity", "Reopen the app",
            "Reopen it, please", "Bring back that one", "Open the login flow board again", "Show me the login flow board again", "Show me the chart of sales again",
            "Show my board about nullity", "Can you open my rank nullity diagram, please?", "Bring back the last board", "bring that board back",
            "Show me the last diagram again", "Bring back the flow chart", "Re-open the math board", "Get the login board back",
        ] {
            XCTAssertNotNil(ShelfPhrase(sentence), sentence)
            for soFar in beginnings(of: sentence) { XCTAssertTrue(ShelfPhrase.mayBecome(soFar, in: entries), soFar) }
        }
    }

    func testEveryBeginningOfARequestForLaTeXIsNoticed() {
        for sentence in [
            "Copy that as LaTeX", "Hey Wisp, copy it as LaTeX to my clipboard", "Copy what you just drew as LaTeX", "I'd like the LaTeX of your diagram",
            "OK, now copy these equations as LaTeX", "Copy that as LaTeX for me right now", "Copy the proof you just gave me as LaTeX", "What's the LaTeX for this?",
            "Can I get the LaTeX code for the second equation on this page?", "Copy the LaTeX of the formula I'm pointing at", "How do I write this in LaTeX?", "Show me how to write this in LaTeX",
            "Give me the LaTeX for this and put it on my clipboard", "Could you LaTeX this up for me", "Copy that as LaTeX so I can paste it into Overleaf",
            "Copy that as LaTeX to paste into my problem set", "Copy that as LaTeX so that I can use it in my paper", "Give me the exact LaTeX of this formula",
            "Copy that as LaTeX without the reasons", "Copy the derivation without reasons as LaTeX", "Copy the long exact sequence as LaTeX",
            "copy that as la tech", "What is the correct lay tek for this", "Thank you, now copy that as LaTeX", "Give me your answer in LaTeX", "The LaTeX for the second equation here",
        ] {
            XCTAssertNotNil(LaTeXWords.wish(in: sentence), sentence)
            for soFar in beginnings(of: sentence) { XCTAssertTrue(LaTeXWords.mayBecomeWish(soFar), soFar) }
        }
    }

    func testEveryBeginningOfARequestToCopyABoardIsNoticed() {
        for sentence in [
            "Copy that board", "Hey Wisp, can you copy the board to my clipboard, please?", "Okay, copy it", "Great, now copy all of it", "Copy the whole reply for me",
            "I want to copy your answer", "Copy the last line of code", "Grab that command, thanks", "Copy that",
        ] {
            XCTAssertNotNil(CopyWords.wish(in: sentence), sentence)
            for soFar in beginnings(of: sentence) { XCTAssertTrue(CopyWords.mayBecomeWish(soFar), soFar) }
        }
        for sentence in ordinary { XCTAssertFalse(CopyWords.mayBecomeWish(sentence), sentence) }
    }

    func testEveryBeginningOfAWishAboutMarksIsNoticed() {
        for sentence in [
            "Keep that there", "Okay, can you keep that there please?", "Leave it on the screen", "Keep all the marks where they are", "Pin those circles", "Don't clear that",
            "Do not remove the marks", "Clear that", "Clear all of it now", "Take the marks away", "Remove your marks, please", "Wipe the screen",
            "Keep that one there until I'm done", "Let that stay for a bit", "Get rid of all the marks", "Take that off the screen", "Keep both of them on my screen",
        ] {
            XCTAssertNotNil(MarkWords.wish(in: sentence), sentence)
            for soFar in beginnings(of: sentence) { XCTAssertTrue(MarkWords.mayBecomeWish(soFar), soFar) }
        }
    }

    // MARK: - Everything else

    private let ordinary = [
        "What does this button do", "How do I export this as a PDF", "Why is the kernel a subspace", "Where do I find the chart button",
        "Open notes and write a shopping list", "Open Safari and go to the news", "Show me where the save button is", "Show me how to export a PDF",
        "Show me the settings for this", "Can you explain the second line again", "What is the capital of France", "Delete the draft in Mail",
        "Bring back the tab I closed", "Get me a coffee table under two hundred", "I'm stuck on part b of this", "Give me an example of a ring",
        "Tell me what this error means", "Is this proof correct so far", "Click the first search result", "Check my proof please and thank you",
    ]

    func testOrdinaryQuestionsAreNotHeldUp() {
        for sentence in ordinary {
            XCTAssertFalse(VoiceWords.mayBecomeWish(sentence), sentence)
            XCTAssertFalse(CaptionWords.mayBecomeWish(sentence), sentence)
            XCTAssertFalse(TutorWords.mayBecomeWish(sentence), sentence)
            XCTAssertFalse(ShelfPhrase.mayBecome(sentence, in: entries), sentence)
            XCTAssertFalse(LaTeXWords.mayBecomeWish(sentence), sentence)
            for isHidden in [true, false] { XCTAssertFalse(PresenceWords.mayBecomeWish(sentence, isHidden: isHidden), sentence) }
            XCTAssertFalse(RememberWords.mayBecomeWish(sentence), sentence)
            XCTAssertFalse(MarkWords.mayBecomeWish(sentence), sentence)
        }
    }

    /// Without a board that has the name, the shelf leaves the sentence to Claude.
    func testWithoutBoardsOnlyTheShelfItselfCanBeMeant() {
        for sentence in ["Open notes", "Bring back the rank nullity board", "Show me the last", "Reopen it"] {
            XCTAssertFalse(ShelfPhrase.mayBecome(sentence, in: []), sentence)
        }
        for sentence in ["Show me", "Show all my", "Where are", "Open my", ""] { XCTAssertTrue(ShelfPhrase.mayBecome(sentence, in: []), sentence) }
    }

    /// "Open notes" can be the board, and then "and" settles it.
    func testAnAppWithTheNameOfABoardWaitsForOneMoreWord() {
        let notes = [ShelfEntry(title: "Notes on kernels", kind: "math", date: .now, lines: [])]
        XCTAssertTrue(ShelfPhrase.mayBecome("open notes", in: notes))
        XCTAssertTrue(ShelfPhrase.mayBecome("open notes and", in: notes))
        XCTAssertFalse(ShelfPhrase.mayBecome("open notes and write", in: notes))
        XCTAssertFalse(ShelfPhrase.mayBecome("open notes", in: entries))
    }

    /// It is asked for every word that is heard.
    func testItTakesNoTime() {
        let many = (0 ..< 500).map { ShelfEntry(title: "Board \($0)", kind: "math", date: .now, lines: Array(repeating: "@math \"x + y = z\" \"because\"", count: 12)) }
        let time = ContinuousClock().measure {
            for sentence in ordinary {
                _ = (TutorWords.mayBecomeWish(sentence), ShelfPhrase.mayBecome(sentence, in: many), LaTeXWords.mayBecomeWish(sentence))
                _ = (VoiceWords.mayBecomeWish(sentence), PresenceWords.mayBecomeWish(sentence, isHidden: true), RememberWords.mayBecomeWish(sentence))
                _ = (MarkWords.mayBecomeWish(sentence), CaptionWords.mayBecomeWish(sentence))
            }
        }
        XCTAssertLessThan(time / ordinary.count, .milliseconds(8))
        print("Looked through in \(time / ordinary.count)")
    }
}
