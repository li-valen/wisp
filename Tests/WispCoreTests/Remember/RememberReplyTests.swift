import XCTest
@testable import WispCore

/// What Wisp says back, so that the person hears at once whether it was understood.
final class RememberReplyTests: XCTestCase {
    private func assertReply(_ text: String, _ words: String, in app: String? = nil, line: UInt = #line) {
        XCTAssertEqual(RememberReply.kept(text, in: app), words, line: line)
    }

    func testAFactIsSaidBack() {
        assertReply("I use Arc", "Okay, you use Arc.")
        assertReply("I'm left-handed", "Okay, you're left-handed.")
        assertReply("I\u{2019}ve moved to Lisbon", "Okay, you\u{2019}ve moved to Lisbon.")
        assertReply("My thesis is about elliptic curves", "Okay, your thesis is about elliptic curves.")
        assertReply("I was born in Lisbon, and I am 20", "Okay, you were born in Lisbon, and you are 20.")
        assertReply("Anna is my sister", "Okay, Anna is your sister.")
        assertReply("The exam is on January 14", "Okay, the exam is on January 14.")
        assertReply("code should be in Python", "Okay, code should be in Python.")
        assertReply("I code in C++", "Okay, you code in C++.")
        assertReply("I sign with Best, Sam", "Okay, in Mail you sign with Best, Sam.", in: "Mail")
    }

    func testANameIsUsedAtOnce() {
        assertReply("Call me Sam", "Okay, Sam.")
        assertReply("My name is Sam Wu", "Okay, Sam Wu.")
    }

    func testAWishIsSaidBackAsAPromise() {
        assertReply("Answer in French", "Okay, I'll answer in French.")
        assertReply("Always explain the steps", "Okay, I'll always explain the steps.")
        assertReply("Never use emojis", "Okay, I'll never use emojis.")
        assertReply("Don't use emojis", "Okay, I won't use emojis.")
        assertReply("Sign with Best, Sam", "Okay, in Mail I'll sign with Best, Sam.", in: "Mail")
        assertReply("Give me one step at a time", "Okay, I'll give you one step at a time.")
        assertReply("Always keep your answers short", "Okay, I'll always keep my answers short.")
        assertReply("No emojis", "Okay, no emojis.")
    }

    /// Better plain than wrong.
    func testWhatIsHardToTurnAroundIsNotTried() {
        assertReply("I like it when you are brief", "Okay, I'll remember that.")
        assertReply("We meet on Fridays", "Okay, I'll remember that.")
        assertReply("We meet on Fridays", "Okay, I'll remember that for Mail.", in: "Mail")
        assertReply("Open links in Arc", "Okay, I'll open links in Arc.")
        assertReply("Links go to Arc", "Okay, I'll remember that.")
        assertReply("I " + String(repeating: "really ", count: 20) + "like Arc", "Okay, I'll remember that.")
    }

    func testAFewThingsAreReadOut() throws {
        let kept = try Remembered().keeping("I use Arc", in: nil).keeping("Call me Sam", in: nil).keeping("I sign with Best, Sam", in: RememberWordsTests.mail)
        XCTAssertEqual(RememberReply.list(kept), "You use Arc. I call you Sam. In Mail, you sign with Best, Sam.")
        let wishes = try Remembered().keeping("Answer in French", in: nil).keeping("Don't use emojis", in: nil)
        XCTAssertEqual(RememberReply.list(wishes), "I answer in French. I don't use emojis.")
        XCTAssertEqual(RememberReply.list(try Remembered().keeping("The exam is on January 14", in: nil)), "The exam is on January 14.")
        XCTAssertEqual(RememberReply.list(try Remembered().keeping("Always be brief", in: nil).keeping("Be formal", in: nil)), "I'm always brief. I'm formal.")
    }

    func testManyThingsAreOnlyCounted() throws {
        let kept = try (1 ... 7).reduce(Remembered()) { try $0.keeping("Fact \($1)", in: nil) }
        XCTAssertEqual(RememberReply.list(kept), "Seven things. Here they are.")
        XCTAssertEqual(RememberReply.list(Remembered()), "Nothing yet. Say “remember that I use Arc”, and I'll keep it.")
    }

    func testEveryRefusalSaysWhatToDo() {
        for refusal in [Remembered.Refusal.tooLong, .secret, .full, .fullFor("Mail"), .tooManyApps] {
            let words = RememberReply.refused(refusal)
            XCTAssertTrue(words.hasSuffix(".") || words.hasSuffix("?"), words)
            XCTAssertLessThan(words.count, 110, words)
        }
    }
}
