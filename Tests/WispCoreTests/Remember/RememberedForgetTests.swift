import XCTest
@testable import WispCore

/// What a sentence takes off the list, and what it must leave alone.
final class RememberedForgetTests: XCTestCase {
    private let mail = RememberWordsTests.mail

    private func filled(_ facts: [String], notes: [String] = []) throws -> Remembered {
        let withFacts = try facts.reduce(Remembered()) { try $0.keeping($1, in: nil) }
        return try notes.reduce(withFacts) { try $0.keeping($1, in: mail) }
    }

    private func found(_ sentence: String, in kept: Remembered, line: UInt = #line) -> Remembered.Found {
        guard case let .forget(text, naming)? = RememberWords.wish(in: sentence, apps: RememberWordsTests.apps) else { return .nothing }
        return kept.found(text, by: naming)
    }

    func testWhatIsRepeatedGoes() throws {
        let kept = try filled(["I use Arc", "I use Slack at work", "Call me Sam", "I never use Chrome at work"], notes: ["I sign with Best, Sam"])
        XCTAssertEqual(found("Forget that I use Arc", in: kept), .these([.fact("I use Arc")]))
        XCTAssertEqual(found("Forget that I use slack", in: kept), .these([.fact("I use Slack at work")]))
        XCTAssertEqual(found("Don't remember that I use Arc", in: kept), .these([.fact("I use Arc")]))
        XCTAssertEqual(found("Forget how I sign in Mail", in: kept), .these([.note("I sign with Best, Sam", app: "Mail")]))
        XCTAssertEqual(found("Forget my name", in: kept), .these([.fact("Call me Sam")]))
        XCTAssertEqual(found("Stop calling me Sam", in: kept), .these([.fact("Call me Sam")]))
        XCTAssertEqual(found("Forget that I use Safari", in: kept), .nothing)
        XCTAssertEqual(found("Forget that I use Chrome", in: kept), .nothing, "The list says the opposite")
        XCTAssertEqual(kept.found("that I use", by: .words), .unclear)
        XCTAssertEqual(kept.found("that", by: .words), .nothing, "No word names anything")
    }

    /// "Never mind, forget about the email" mostly means one that is being written.
    func testAWordInCommonTakesNothingOff() throws {
        let facts = [
            "My email is sam@example.com", "Anna is my sister", "I use Slack at work", "I prefer short answers", "My thesis is about elliptic curves",
        ]
        let kept = try filled(facts, notes: ["Keep it short"])
        for sentence in ["Forget about the email", "Forget the email", "Forget about work", "Forget about answers", "Forget about the thesis"] {
            XCTAssertEqual(found(sentence, in: kept), .unclear, sentence)
        }
        for sentence in [
            "Never mind, forget about the email", "Never mind, forget the email", "Actually never mind forget about Anna", "Forget about this",
            "Forget about it", "Forget about the mail", "Forget about Lena",
        ] {
            XCTAssertEqual(found(sentence, in: kept), .nothing, sentence)
        }
    }

    func testAWholeThingGoes() throws {
        let facts = [
            "My email is sam@example.com", "Anna is my sister", "I use Arc", "My thesis is about elliptic curves", "My sister's name is Anna",
        ]
        let kept = try filled(facts, notes: ["Keep it short", "Use tabs"])
        XCTAssertEqual(found("Forget my email", in: kept), .these([.fact("My email is sam@example.com")]))
        XCTAssertEqual(found("Forget about Anna", in: kept), .these([.fact("Anna is my sister")]))
        XCTAssertEqual(found("Forget about Arc", in: kept), .these([.fact("I use Arc")]))
        XCTAssertEqual(found("Forget Arc", in: kept), .these([.fact("I use Arc")]))
        for sentence in ["Forget what I told you about Arc", "Forget that thing about Arc", "Forget the thing about Arc"] {
            XCTAssertEqual(found(sentence, in: kept), .these([.fact("I use Arc")]), sentence)
        }
        XCTAssertEqual(found("Forget about my thesis", in: kept), .these([.fact("My thesis is about elliptic curves")]))
        for sentence in ["Forget the notes for Mail", "Forget the Mail notes", "Forget everything about Mail", "Forget about Mail"] {
            XCTAssertEqual(found(sentence, in: kept), .these([.note("Keep it short", app: "Mail"), .note("Use tabs", app: "Mail")]), sentence)
        }
    }

    /// The way back from "from now on answer in French".
    func testAStandingWishCanBeStopped() throws {
        let kept = try filled(["Answer in French", "Never use emojis", "I use Arc", "Sign with Best, Sam", "Be formal"])
        for sentence in [
            "Stop answering in French", "Stop speaking French", "Don't answer in French anymore", "Forget that you should answer in French",
            "Stop answering in French, please", "Forget to answer in French",
        ] {
            XCTAssertEqual(found(sentence, in: kept), .these([.fact("Answer in French")]), sentence)
        }
        XCTAssertEqual(found("Stop signing with Best, Sam", in: kept), .these([.fact("Sign with Best, Sam")]))
        XCTAssertEqual(found("Stop being so formal", in: kept), .these([.fact("Be formal")]))
        XCTAssertEqual(found("Stop using emojis", in: kept), .nothing, "That is what the list says already")
        XCTAssertEqual(found("Stop using Arc", in: kept), .nothing, "That is about the person")
        XCTAssertEqual(found("Stop answering in English", in: kept), .nothing)
        for sentence in ["Stop saying that", "Stop it", "Don't use that again", "Stop doing that"] { XCTAssertEqual(found(sentence, in: kept), .nothing, sentence) }
    }

    func testItIsSaidWhatWent() {
        func assertWords(_ words: String, _ places: Remembered.Place..., line: UInt = #line) { XCTAssertEqual(RememberReply.forgotten(places), words, line: line) }
        assertWords("Okay, I forgot your email.", .fact("My email is sam@example.com"))
        assertWords("Okay, I forgot that you use Arc.", .fact("I use Arc"))
        assertWords("Okay, I forgot that your thesis is about elliptic curves.", .fact("My thesis is about elliptic curves"))
        assertWords("Okay, I forgot your name.", .fact("Call me Sam"))
        assertWords("Okay, I forgot that in Mail you sign with Best, Sam.", .note("I sign with Best, Sam", app: "Mail"))
        assertWords("Okay, “Answer in French” is off the list.", .fact("Answer in French"))
        assertWords("Okay, “Keep it short” is off the list for Mail.", .note("Keep it short", app: "Mail"))
        assertWords("Okay, “Anna is my sister” is off the list.", .fact("Anna is my sister"))
        assertWords("Okay, that's off the list.", .fact("I " + String(repeating: "really ", count: 20) + "like Arc"))
        assertWords("Okay, I forgot what was for Mail.", .note("Keep it short", app: "Mail"), .note("Use tabs", app: "Mail"))
        assertWords("Okay, I forgot those.", .fact("Call me Sam"), .fact("My name is Sam Wu"))
    }
}
