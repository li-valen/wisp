import XCTest
@testable import WispCore

/// What Claude is told when nothing came of a wish, so that it neither says "okay, I'll remember" nor sends the person round in a circle.
final class NotKeptTests: XCTestCase {
    private func assertReason(_ reason: NotKept?, _ sentences: [String], line: UInt = #line) {
        for sentence in sentences { XCTAssertEqual(RememberWords.notKept(sentence), reason, sentence, line: line) }
    }

    func testEverySentenceThatAsksForItGetsItsReason() {
        assertReason(.saidOtherwise, [
            "Remember that I use Arc and open it", "I use Arc, remember that.", "Make a note that I use Arc", "Note that I use Arc",
            "In my mails, remember that I sign with Best", "Call me Robin, not Wu", "Remember this",
            "Answer in French from now on, what is a kernel?",
        ])
        assertReason(.setting, ["From now on speak slower", "From now on don't ask before you send something", "Never ask me for confirmation from now on"])
        assertReason(.onlyForNow, ["Remember that this is my thesis", "Remember that my deadline is tomorrow", "Never use this font again"])
        assertReason(.reminder, [
            "Remember to buy milk", "Don't forget to save", "Remember to call Mom tonight", "Remember that I need to leave at five",
            "Remember to sign the form",
        ])
        assertReason(.notOnList, [
            "Forget that I use Safari", "Stop answering in French", "Don't remember that I use Arc", "Forget Arc", "Forget the last fact",
            "Forget the notes for Mail", "Forget that", "Never mind, forget about the email", "Don't answer in French anymore",
        ])
    }

    func testOtherQuestionsGetNoNote() {
        assertReason(nil, [
            "Remind me to buy milk", "Do you remember what I asked", "Do you remember that I use Arc?", "What does this button do",
            "How do I forget that network?", "I can't remember my password", "Remember when we looked at this", "What was that again",
            "Always show the bookmarks bar", "Never show this again please", "Stop the music in Spotify", "Stop scrolling", "Forget my last question",
            "Save that as a PDF", "Make a note of the second line", "Call me a cab", "Don't click on that yet", "What changes from now on?",
            "Is this fixed from now on?", "Never give up",
        ] + RememberSentences.notHeldUp.filter { $0.hasPrefix("Talk") || $0.hasPrefix("Answer") || $0.hasPrefix("Be ") })
    }

    /// Whoever did what the advice says must not get it again.
    func testOnlyWhoSaidMoreIsToldHowToSayIt() {
        let kept = Remembered()
        for reason in [NotKept.setting, .onlyForNow, .reminder, .notOnList] {
            XCTAssertFalse(kept.note(about: reason).contains("begins with"), "\(reason)")
        }
        let note = kept.note(about: .saidOtherwise)
        XCTAssertTrue(note.contains("begins with \"remember that\""), note)
        for reason in [NotKept.saidOtherwise, .setting, .onlyForNow, .reminder, .notOnList] {
            let note = kept.note(about: reason)
            XCTAssertTrue(note.hasPrefix("A note from Wisp: nothing was"), note)
            XCTAssertLessThan(note.split(separator: " ").count, 80, note)
            XCTAssertFalse(note.contains("@"), note)
        }
        XCTAssertTrue(kept.note(about: .setting).contains("panel"))
    }

    /// Otherwise Claude says "okay", and French is back with the next question.
    func testClaudeIsToldWhichWishesStillCount() throws {
        let kept = try Remembered().keeping("Answer in French", in: nil).keeping("I use Arc", in: nil).keeping("No emojis", in: nil)
        let note = kept.note(about: .notOnList)
        XCTAssertTrue(note.contains("still counts for every question: \"Answer in French\""), note)
        XCTAssertFalse(note.contains("I use Arc"), note)
        XCTAssertFalse(try Remembered().keeping("I use Arc", in: nil).note(about: .notOnList).contains("still counts"))
    }

    /// Nothing on the list may loosen what is asked before a risky step.
    func testTheListChangesNothingAboutRiskySteps() throws {
        let text = try Remembered().keeping("I use Arc", in: nil).instructions
        XCTAssertTrue(text.contains("change nothing about which steps you may send and which of them end with sends, deletes, pays or submits"), text)
    }
}
