import XCTest
@testable import WispCore

/// Which sentences Wisp keeps, forgets or lists by itself, and which are questions for Claude after all.
final class RememberWordsTests: XCTestCase {
    static let mail = KnownApp(name: "Mail", bundleID: "com.apple.mail")
    static let code = KnownApp(name: "Visual Studio Code", bundleID: "com.microsoft.VSCode")
    static let word = KnownApp(name: "Microsoft Word", bundleID: "com.microsoft.Word")
    static let front = KnownApp(name: "Notes", bundleID: "com.apple.Notes")

    static let apps = AppNames(
        named: { ["mail": mail, "vs code": code, "visual studio code": code, "word": word][$0.lowercased()] }, inFront: { front }
    )

    private func wish(_ sentence: String) -> RememberWish? { RememberWords.wish(in: sentence, apps: Self.apps) }

    private func assertKept(_ sentence: String, _ text: String, in app: KnownApp? = nil, line: UInt = #line) {
        guard case let .keep(said, found) = wish(sentence) else { return XCTFail("\(sentence): not kept", line: line) }
        XCTAssertEqual(Remembered.written(said), text, sentence, line: line)
        XCTAssertEqual(found, app, sentence, line: line)
    }

    // MARK: - Keeping

    func testWhatIsSaidAfterRememberIsKept() {
        assertKept("Remember that I use Arc", "I use Arc")
        assertKept("Hey Wisp, please remember that I use Arc, not Chrome.", "I use Arc, not Chrome")
        assertKept("Can you remember that I'm left-handed?", "I'm left-handed")
        assertKept("Remember that I use Arc?", "I use Arc")
        assertKept("Remember I\u{2019}m allergic to nuts", "I\u{2019}m allergic to nuts")
        assertKept("Remember: I use metric units.", "I use metric units")
        assertKept("remember that my thesis is about elliptic curves", "My thesis is about elliptic curves")
        assertKept("Remember my name is Sam", "My name is Sam")
        assertKept("Remember that Anna is my sister", "Anna is my sister")
        assertKept("Remember that the exam is on January 14", "The exam is on January 14")
        assertKept("Don't forget that I use Arc", "I use Arc")
        assertKept("Keep in mind that I'm a beginner, please", "I'm a beginner")
        assertKept("Remember that I use Arc. I also use Slack.", "I use Arc. I also use Slack")
        assertKept("Remember that Lena's birthday is on May 4", "Lena's birthday is on May 4")
        assertKept("Remember that we meet on Fridays", "We meet on Fridays")
        assertKept("Remember that I code in C", "I code in C")
        assertKept("Remember that when I say pset I mean problem set", "When I say pset I mean problem set")
        assertKept("Remember that this semester I take Math 12", "This semester I take Math 12")
        assertKept("Um, so remember that iPhones are what I develop for", "iPhones are what I develop for")
    }

    func testANameIsKept() {
        for sentence in ["Call me Sam", "Please call me Sam.", "You can call me Sam", "Call me Sam from now on", "From now on, call me Sam", "Wisp, call me Sam!"] {
            assertKept(sentence, "Call me Sam")
        }
        assertKept("Call me Professor Wu", "Call me Professor Wu")
    }

    func testAStandingWishIsKept() {
        assertKept("From now on answer in French", "Answer in French")
        assertKept("From now on, please answer in French.", "Answer in French")
        assertKept("Answer in French from now on", "Answer in French")
        assertKept("From now on I want short answers", "I want short answers")
        assertKept("Always answer in French", "Always answer in French")
        assertKept("Never answer with more than two sentences", "Never answer with more than two sentences")
        assertKept("Remember to always explain the steps", "Always explain the steps")
        assertKept("Remember to never use emojis", "Never use emojis")
        assertKept("Remember to answer in French", "Answer in French")
        assertKept("Remember to answer in French from now on", "Answer in French")
        assertKept("Remember to call me Sam", "Call me Sam")
        assertKept("Shorter answers from now on", "Shorter answers")
        assertKept("From now on don't use emojis", "Don't use emojis")
    }

    func testWhatIsSaidAboutOneAppCountsOnlyThere() {
        assertKept("Remember that in Mail I sign with Best, Sam", "I sign with Best, Sam", in: Self.mail)
        assertKept("Remember that in the Mail app, I sign with Best, Sam.", "I sign with Best, Sam", in: Self.mail)
        assertKept("In Mail, remember that I sign with Best, Sam", "I sign with Best, Sam", in: Self.mail)
        assertKept("Remember that when I'm in Mail I sign with Best, Sam", "I sign with Best, Sam", in: Self.mail)
        assertKept("From now on, in Mail, sign with Best, Sam", "Sign with Best, Sam", in: Self.mail)
        assertKept("From now on, whenever I'm in Mail, be formal", "Be formal", in: Self.mail)
        assertKept("In Mail from now on sign with Best, Sam", "Sign with Best, Sam", in: Self.mail)
        assertKept("Remember that in VS Code I use tabs", "I use tabs", in: Self.code.called("VS Code"))
        assertKept("Remember that in Visual Studio Code I use tabs", "I use tabs", in: Self.code)
        assertKept("Remember that in this app I write in lowercase", "I write in lowercase", in: Self.front)
        assertKept("Remember that I write in lowercase in this app", "I write in lowercase", in: Self.front)
    }

    func testWhatIsNoAppStaysInTheSentence() {
        assertKept("Remember that in French I say tu", "In French I say tu")
        assertKept("Remember that I was born in Lisbon", "I was born in Lisbon")
        // Where something is written is no app that it only counts in.
        assertKept("Remember that I write my letters in Word", "I write my letters in Word")
        assertKept("From now on open documents in Word", "Open documents in Word")
        assertKept("Remember that for mail I use Spark", "For mail I use Spark")
        assertKept("From now on answer in French", "Answer in French")
    }

    func testWithoutAnAppInFrontWispHasToAsk() {
        let nowhere = AppNames(named: { _ in nil }, inFront: { nil })
        XCTAssertEqual(RememberWords.wish(in: "Remember that in this app I use tabs", apps: nowhere), .unknownApp)
    }

    // MARK: - Forgetting and telling

    func testForgetting() {
        for sentence in ["Forget that", "Forget that, please.", "No, forget that", "Actually, forget it", "Don't remember that", "Never mind, forget that"] {
            XCTAssertEqual(wish(sentence), .forgetLast, sentence)
        }
        XCTAssertEqual(wish("Forget that I use Arc"), .forget("I use Arc", by: .words))
        XCTAssertEqual(wish("You can forget that I use Arc."), .forget("I use Arc", by: .words))
        XCTAssertEqual(wish("Forget my name"), .forget("my name", by: .subject))
        XCTAssertEqual(wish("Forget about Arc"), .forget("Arc", by: .subject))
        XCTAssertEqual(wish("Stop calling me Sam"), .forget("call me Sam", by: .words))
        XCTAssertEqual(wish("Don't call me Sam anymore"), .forget("call me Sam", by: .words))
        for sentence in ["Forget everything about me", "Forget everything you know about me", "Please forget all you know about me."] {
            XCTAssertEqual(wish(sentence), .forgetAll, sentence)
        }
    }

    func testTelling() {
        for sentence in [
            "What do you know about me?", "Hey Wisp, what do you know about me", "What do you remember about me", "What have you remembered?",
            "What did I ask you to remember?", "Show me what you know about me", "Tell me what you remember about me",
        ] {
            XCTAssertEqual(wish(sentence), .tell, sentence)
        }
    }

    // MARK: - Questions for Claude

    /// Said to Claude for the problem at hand. Kept for good, it would go along with every question and be wrong for the next problem.
    static let forTheProblem = [
        "Remember that V is the space of polynomials", "Remember that T is linear", "Remember that the kernel is a subspace", "Remember that it is finite-dimensional",
        "Remember that we assume the field is algebraically closed", "Remember that if n is even this fails", "Remember that you can't divide by zero",
        "Remember that I want to prove that V is finite-dimensional", "Remember that I need to show closure", "Remember that I'm trying to show closure",
        "From now on V is fixed", "From now on call the kernel K", "Remember that we showed that already", "Remember that I need to leave at five",
        "Remember that my T is linear", "Remember that the limit may not exist",
    ]

    func testWhatBelongsToTheProblemAtHandIsForClaude() {
        for sentence in Self.forTheProblem {
            XCTAssertNil(wish(sentence), sentence)
            XCTAssertTrue(RememberWords.asksForMemory(sentence), sentence)
        }
    }

    static let forClaude = [
        "Remember to buy milk", "Remind me to buy milk", "Remember", "Remember this", "Remember that", "Remember the milk", "Do you remember what I asked",
        "Do you remember that I use Arc?", "Remember what I said about the kernel?", "Remember when we looked at this", "Remember that board?", "Remember to answer Anna", "Remember to call Mom", "Remember to call me back",
        "Remember that board about kernels", "Remember that this is my thesis", "Remember that these are the final numbers", "Remember I asked about the kernel",
        "Remember that I asked you about the kernel", "Remember that I use Arc and open it", "Remember that I use Arc and tell me how to install it",
        "Remember that I use Arc. What does this button do?", "Remember that I use Arc. Open it.", "Remember that I use Arc, so how do I import my bookmarks?",
        "Call me a cab", "Call me back", "Call me later", "Call me when you are done", "Call mom", "Call me", "I use Arc", "My name is Sam", "I prefer the left one",
        "I always get this error", "Always show the bookmarks bar", "Always", "Never mind", "Never give up", "Answer in French", "Answer this mail",
        "From now on", "From now on speak slower", "From now on don't ask before you send something", "Turn off the sound from now on",
        "From now on write your answers", "Talk to me from now on", "From now on read your answers out loud", "From now on don't talk",
        "Forget the last question", "Forget that I asked", "Forget", "What do you know about eigenvalues", "What do you know about me and math",
        "I can't remember my password", "Write that I always use Arc", "How do I remember that?", "How do I forget that network?", "In Mail find the last message from Anna",
        "In Mail always show the sidebar", "Keep in mind", "Don't forget to save", "What did I ask you?",
    ]

    func testEverythingElseIsForClaude() {
        for sentence in Self.forClaude { XCTAssertNil(wish(sentence), sentence) }
    }

    /// Claude answers these, and must not say that something was kept.
    func testClaudeIsToldWhenAWishToRememberWasNotTaken() {
        for sentence in [
            "Remember that I use Arc and open it", "Remember that this is my thesis", "I use Arc, remember that.", "From now on speak slower", "Remember this",
            "Remember that I use Arc. What does this button do?", "Forget that I use Safari", "In my mails, remember that I sign with Best",
            "From now on don't ask before you send something",
        ] {
            XCTAssertTrue(RememberWords.asksForMemory(sentence), sentence)
        }
        for sentence in [
            "Remember to buy milk", "Remind me to buy milk", "Do you remember what I asked", "Do you remember that I use Arc?", "What does this button do",
            "How do I forget that network?", "I can't remember my password", "Remember when we looked at this", "Don't forget to save", "What was that again",
        ] {
            XCTAssertFalse(RememberWords.asksForMemory(sentence), sentence)
        }
    }

    /// No sentence is for two features.
    func testWhatOtherFeaturesKnowIsNotTaken() {
        for sentence in [
            "Show my boards", "Bring back the last board", "Copy that as LaTeX", "Another hint", "Show me the answer", "Turn hints first off", "Just give me the answers",
            "Play it again", "Again", "Do it for me", "Do step two", "Check my proof", "Next gap", "Stop", "Undo that", "Yes please",
        ] {
            XCTAssertNil(wish(sentence), sentence)
        }
        for sentence in ["Remember that I use Arc", "Call me Sam", "Forget that", "What do you know about me", "Show me what you know about me", "Stop calling me Sam", "From now on answer in French"] {
            XCTAssertNil(TutorWords.wish(in: sentence), sentence)
            XCTAssertNil(ShelfPhrase(sentence), sentence)
            XCTAssertNil(LaTeXWords.wish(in: sentence), sentence)
            XCTAssertNil(ProofWords.request(in: sentence, isOpen: true), sentence)
            XCTAssertNil(HandoverWords.scope(of: sentence, after: .offered), sentence)
        }
    }

    // MARK: - While somebody still talks

    private func beginnings(of sentence: String) -> [String] {
        let words = sentence.split(separator: " ")
        return (0 ... words.count).map { words.prefix($0).joined(separator: " ") }
    }

    func testEveryBeginningOfAWishIsNoticed() {
        for sentence in [
            "Hey Wisp, please remember that I use Arc, not Chrome.", "Can you remember that I'm left-handed?", "Remember I'm allergic to nuts", "Remember my name is Sam",
            "Don't forget that I use Arc", "Keep in mind that I'm a beginner", "You can call me Sam", "Call me Sam from now on", "From now on, please answer in French.",
            "Answer in French from now on", "Always answer in French", "Remember to never use emojis", "Remember that in Mail I sign with Best, Sam",
            "In Mail, remember that I sign with Best, Sam", "In VS Code remember that I use tabs", "In Mail from now on sign with Best, Sam",
            "No, forget that", "Forget that I use Arc", "Forget my name", "Forget everything you know about me", "Hey Wisp, what do you know about me", "What did I ask you to remember?",
            "Show me what you know about me", "Don't remember that", "Remember to answer in French", "Remember to call me Sam", "Stop calling me Sam", "Forget about Arc",
            "Do you know anything about me?", "What's in your memory?", "When I'm in Mail, remember that I sign with Best, Sam",
        ] {
            XCTAssertNotNil(wish(sentence), sentence)
            for soFar in beginnings(of: sentence) { XCTAssertTrue(RememberWords.mayBecomeWish(soFar), soFar) }
        }
    }

    /// From the fourth word on a question goes out before the keys are up, and none of these may wait.
    static let ordinary = [
        "What does this button do", "What do you see on this page", "What do you think about this", "How do I export this as a PDF", "Show me where the save button is",
        "Show me what this does", "Call mom on FaceTime now", "Can you explain the second line again", "Open notes and write a shopping list", "Remind me to buy milk",
        "Do you remember what I asked", "Remember when we looked at this", "Remember to buy milk today", "In Excel freeze the first row", "In mail archive everything",
        "In Mail find the last message", "Don't click on that yet", "Keep this window on top", "Always show the bookmarks bar", "Never show this again please",
        "Answer this mail with yes", "Answer the first question here", "From what year is this", "Reply that I'm coming", "Reply with a thumbs up", "Tell me what this error means",
        "No I meant the other one", "Don't call Anna yet please", "Stop the music in Spotify", "What's in this picture here", "Do you know what this is", "Remember to call Mom tonight",
        "For this essay write an outline", "Forget about this and open Notes", "Is this proof correct so far", "Could you open the settings",
    ]

    func testOrdinaryQuestionsAreNotHeldUp() {
        for sentence in Self.ordinary {
            XCTAssertNil(wish(sentence), sentence)
            XCTAssertFalse(RememberWords.mayBecomeWish(sentence), sentence)
        }
    }

    /// That reads the application folders, which takes a moment.
    func testNobodyLooksForAppsBecauseOfAQuestion() {
        var lookups: [String] = []
        let apps = AppNames(named: { lookups += [$0]; return nil }, inFront: { lookups += ["front"]; return nil })
        for sentence in Self.ordinary + ["In Excel how do I freeze the first row?", "In this app, what is the red button for?", "When I'm in Mail the window is too small", "Remember that I use Arc"] {
            _ = (RememberWords.wish(in: sentence, apps: apps), RememberWords.mayBecomeWish(sentence), RememberWords.asksForMemory(sentence))
        }
        XCTAssertEqual(lookups, [])
    }

    /// Between the last word and the question, and once for every word that is heard.
    func testItTakesNoTime() {
        let sentences = Self.ordinary + Self.forClaude
        _ = wish(sentences[0])
        let time = ContinuousClock().measure {
            for sentence in sentences { _ = (wish(sentence), RememberWords.mayBecomeWish(sentence), RememberWords.asksForMemory(sentence)) }
        }
        XCTAssertLessThan(time / sentences.count, .milliseconds(1))
        print("Looked for a wish in \(time / sentences.count)")
    }
}
