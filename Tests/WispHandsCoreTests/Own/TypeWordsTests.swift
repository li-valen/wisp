import HeadStartCore
import XCTest
@testable import WispHandsCore

/// "Type see you at five": word for word, and only if it is clear that these are the words.
final class TypeWordsTests: XCTestCase {
    private func text(_ sentence: String, isSpoken: Bool = true) -> String? { TypeWords.text(in: sentence, isSpoken: isSpoken, among: OpenWordsTests.names) }

    func testWordsAreTypedAsTheyWereSaid() {
        for (sentence, words) in [
            ("Type see you at five.", "see you at five"), ("type hello", "hello"), ("Please type I'll be there in ten minutes", "I'll be there in ten minutes"), ("Hey Wisp, type Thanks!", "Thanks!"),
            ("Type hello Anna, how are you?", "hello Anna, how are you?"), ("type thanks for the update", "thanks for the update"), ("Type that works for me.", "that works for me"),
            ("Type it is raining", "it is raining"), ("type 42", "42"), ("Type: see you soon", "see you soon"), ("Can you type yes?", "yes"), ("Type let's meet at 5 p.m.", "let's meet at 5 p.m."),
            ("type thanks and see you soon", "thanks and see you soon"), ("Type well…", "well…"), ("type sounds good, I will send it tomorrow", "sounds good, I will send it tomorrow"),
            ("Type you're right about that.", "you're right about that"), ("type git status", "git status"), ("Type Grüße aus Köln.", "Grüße aus Köln"), ("type all good", "all good"), ("type 你好", "你好"),
            ("type no", "no"), ("Type it's fine.", "it's fine"),
            ("Type on my way.", "on my way"), ("type for sure", "for sure"), ("type happy birthday", "happy birthday"), ("Type meet me in the lobby at noon.", "meet me in the lobby at noon"), ("type I am here", "I am here"),
            ("Type thanks, and let me know.", "thanks, and let me know"), ("type hello there", "hello there"), ("Type sorry, I was in a meeting.", "sorry, I was in a meeting"),
        ] {
            XCTAssertEqual(text(sentence), words, sentence)
        }
    }

    /// The recognizer adds a full stop. A person who types one means it.
    func testTheFullStopOfATypedCommandStays() {
        XCTAssertEqual(text("Type see you at five.", isSpoken: false), "see you at five.")
        XCTAssertEqual(text("type hello  there", isSpoken: false), "hello  there", "nothing of it is tidied up")
    }

    func testWhatIsInQuotesIsTypedWhateverItSays() {
        for (sentence, words) in [
            ("Type \"a reply to Anna\"", "a reply to Anna"), ("type “press enter and send it”.", "press enter and send it"), ("Type 'my name'", "my name"), ("type \"see you.\"", "see you."),
            ("type «bonjour à tous»", "bonjour à tous"),
        ] {
            XCTAssertEqual(text(sentence, isSpoken: false), words, sentence)
        }
        for sentence in ["type \"hello\" in the search bar", "type \"a\" and \"b\"", "type \"\"", "type \""] { XCTAssertNil(text(sentence, isSpoken: false), sentence) }
    }

    /// Somebody who describes a text wants Claude to write it.
    func testADescriptionIsForClaude() {
        for sentence in [
            "Type a reply to Anna", "type the date", "Type my name", "type something nice", "type this in French", "Type an apology", "type what I just said", "Type short reply saying no",
            "type reply to Anna", "Type Anna's phone number", "type some placeholder text", "type out the answer", "type it", "type that", "type this", "Type each name on its own line", "type all of it", "type it again",
            "type up the notes", "type your answer", "type", "Type.", "type a", "type quick note for Anna", "type these numbers", "type in the name", "type there",
            "type today's date", "type a hundred words about cats", "type three sentences about the kernel", "type random words", "type username", "type numbers from one to ten", "type and send hello", "type what's on the clipboard",
        ] {
            XCTAssertNil(text(sentence), sentence)
        }
    }

    /// The same without "a" or "the" in front of it.
    func testADescriptionWithoutAnArticleIsForClaude() {
        for sentence in [
            "type LaTeX for the quadratic formula", "type proof that the kernel is a subspace", "type solution to problem three", "type equation for this", "type formula for variance", "type commit message",
            "type command to list files", "type command that lists all files", "type regex for emails", "type SQL query for this", "type query to find all users", "type docstring for this function", "type unit tests for this",
            "type cover letter", "type introduction for my essay", "type conclusion", "type outline of the essay", "type two paragraphs on Rousseau", "type rest of the sentence", "type three bullet points about it",
            "type headline for this", "type haiku about winter", "type tweet about this", "type more formal version", "type polite reply", "Type shorter reply.", "type me a reply", "type me the date", "type nice message", "type short bio", "type thank you email",
        ] {
            XCTAssertNil(text(sentence), sentence)
        }
    }

    /// The same nouns in a sentence of their own.
    func testASentenceAboutATextIsTyped() {
        for words in [
            "got your message", "thanks for the email", "answered your email", "I read the note", "no comment", "thank you for the letter", "love this story", "see the list", "tests passed", "command not found", "me too", "me and Anna are coming",
            "great answer, thank you so much", "solved it", "I'll be in there", "she is in there",
        ] {
            XCTAssertEqual(text("type " + words), words)
        }
    }

    /// Words that go on with where they belong, or with what comes next.
    func testMoreThanTypingIsForClaude() {
        for sentence in [
            "Type hello in the search bar", "type hello into the box", "type 42 in the second cell", "type hello and press enter", "type hello and send it", "Type hello, then hit return", "type hello press enter",
            "type hello in Notes", "type hello into Slack", "type good morning in Spanish", "type hello in all caps", "type hello as the title", "type hello here", "type hello and then open Safari", "type hello new line goodbye",
            "type thanks in the comment field", "type hello in bold", "type hello at the top", "type x plus one in LaTeX",
            "type hello in the chat with Anna", "type hello ten times", "type hello for me", "type hello please", "type 5 plus 3 and tell me the result", "type on my way in the group chat", "type hello in the first empty cell",
            "type hello in there",
        ] {
            XCTAssertNil(text(sentence), sentence)
        }
    }

    /// Programmers and doctors begin questions with that word, too.
    func testAQuestionAboutATypeIsForClaude() {
        for sentence in [
            "Type of element", "type error in line five", "Type mismatch, what does it mean?", "type inference", "type annotations for this",
            "What type is this", "Typed text", "types of cells",
            "type 1 error", "type 2 diabetes", "type two errors", "Type I error", "Type I and type II errors", "Type one versus type two error.", "type 1 and 2 errors", "type 1 vs type 2 errors", "type unknown vs any", "type scale for headings",
            "Type instantiation is excessively deep and possibly infinite.", "Type expected.", "Type annotations needed",
        ] {
            XCTAssertNil(text(sentence), sentence)
        }
        for words in ["1", "2 of them", "one more minute", "two please don't wait", "I made an error"] { XCTAssertEqual(text("type " + words), words) }
    }

    /// Compilers write the name of a type between single quotes. Two pairs of them are no text in quotes.
    func testAnErrorOfACompilerIsForClaude() {
        for sentence in [
            "Type 'string' is not assignable to type 'number'.", "Type 'ContentView' does not conform to protocol 'View'", "Type 'Any' has no subscript members", "Type 'undefined' cannot be used as an index type.ts(2538)",
            "Type 'Promise<string>' is missing the following properties from type 'string': charAt, concat", "Type ‘Foo’ has no member ‘bar’", "Type 'Foo' has no member 'bar'", "Type `Foo` has no field `bar`",
            "type 'a' and 'b'", "type 'hello' in the search bar", "type hello 'Anna'",
        ] {
            XCTAssertNil(text(sentence, isSpoken: false), sentence)
        }
        for (sentence, words) in [
            ("type 'don't worry'", "don't worry"), ("type ‘don’t worry’", "don’t worry"), ("type I'm at James' place", "I'm at James' place"), ("type goin' home", "goin' home"), ("type it's Anna's", "it's Anna's"),
        ] {
            XCTAssertEqual(text(sentence, isSpoken: false), words, sentence)
        }
    }

    /// A line break would be a press of Return, and that can send something.
    func testNoLineBreakIsTyped() {
        for sentence in ["type hello\nthere", "type \"hello\nthere\"", "type hello\u{9}there"] { XCTAssertNil(text(sentence, isSpoken: false), sentence) }
        XCTAssertNil(text("type " + String(repeating: "a", count: LineLimits.typedCharacters + 1)))
    }

    // MARK: - Half a sentence

    func testEveryBeginningIsNoticed() {
        for sentence in [
            "Type see you at five", "Can you type I'll be there in ten minutes", "type that works for me", "type on my way", "Hey Wisp type thanks for the update",
            "type nice message by the way", "type shorter version works for me", "type 2 of them so don't wait",
        ] {
            let words = sentence.split(separator: " ")
            for count in 0 ... words.count {
                let soFar = words.prefix(count).joined(separator: " ")
                XCTAssertTrue(TypeWords.mayBecomeText(soFar, among: OpenWordsTests.names), "“\(soFar)” of “\(sentence)”")
            }
        }
    }

    func testOtherQuestionsAreNotHeldUp() {
        for sentence in [
            "Type a reply to Anna", "type the date", "What type is this", "type hello and send it", "Type error in line five", "Why is this", "type something nice",
            "type 2 diabetes symptoms", "type LaTeX for the quadratic formula", "type I and type II errors",
        ] {
            XCTAssertFalse(TypeWords.mayBecomeText(sentence, among: OpenWordsTests.names), sentence)
        }
    }
}
