import XCTest
@testable import WispCore

/// What is kept, how much of it, and what Claude is told of it.
final class RememberedTests: XCTestCase {
    private let mail = RememberWordsTests.mail, code = RememberWordsTests.code

    private func filled(_ facts: [String], notes: [String] = [], in app: KnownApp? = nil) throws -> Remembered {
        let withFacts = try facts.reduce(Remembered()) { try $0.keeping($1, in: nil) }
        return try notes.reduce(withFacts) { try $0.keeping($1, in: app ?? mail) }
    }

    // MARK: - Limits

    func testTheNewestIsLast() throws {
        XCTAssertEqual(try filled(["I use Arc", "Answer in French"]).facts, ["I use Arc", "Answer in French"])
    }

    /// The later one counts for Claude, so what is said again has to be the later one.
    func testWhatIsSaidAgainMovesToTheEnd() throws {
        XCTAssertEqual(try filled(["Answer in French", "Answer in English", "answer in french"]).facts, ["Answer in English", "Answer in french"])
    }

    func testANewNameTakesThePlaceOfTheOldOne() throws {
        XCTAssertEqual(try filled(["Call me Sam", "I use Arc", "Call me Max"]).facts, ["I use Arc", "Call me Max"])
        XCTAssertEqual(try filled(["My name is Samuel", "Call me Sam"]).facts, ["My name is Samuel", "Call me Sam"])
    }

    func testThereIsRoomForTwelveFacts() throws {
        let full = try filled((1 ... 12).map { "Fact \($0)" })
        XCTAssertThrowsError(try full.keeping("One more", in: nil)) { XCTAssertEqual($0 as? Remembered.Refusal, .full) }
        XCTAssertEqual(try full.keeping("Fact 3", in: nil).facts.last, "Fact 3", "This one is there already")
        XCTAssertEqual(try full.keeping("One more", in: mail).apps.count, 1, "An app has room of its own")
    }

    func testThereIsRoomForFiveNotesInEachOfTenApps() throws {
        let full = try filled([], notes: (1 ... 5).map { "Note \($0)" })
        XCTAssertThrowsError(try full.keeping("One more", in: mail)) { XCTAssertEqual($0 as? Remembered.Refusal, .fullFor("Mail")) }
        let many = try (1 ... 10).reduce(Remembered()) { try $0.keeping("A note", in: KnownApp(name: "App \($1)", bundleID: "app.\($1)")) }
        XCTAssertThrowsError(try many.keeping("A note", in: mail)) { XCTAssertEqual($0 as? Remembered.Refusal, .tooManyApps) }
        XCTAssertEqual(many.apps.count, 10)
    }

    func testALongSentenceIsRefusedAndNeverCut() throws {
        XCTAssertNoThrow(try Remembered().keeping(String(repeating: "a", count: 200), in: nil))
        XCTAssertThrowsError(try Remembered().keeping(String(repeating: "a", count: 201), in: nil)) { XCTAssertEqual($0 as? Remembered.Refusal, .tooLong) }
    }

    func testPasswordsAreRefused() {
        for text in [
            "My password is hunter2", "The wifi password is blue horse", "my passcode is 4821", "My PIN is 4821", "The API key is abc", "My social security number is 123 45 6789",
            "I use sk-ant-api03-AbCdEf0123456789xyz", "My card is 4111 1111 1111 1111", "My security code is 123", "My recovery phrase is apple river stone",
        ] {
            XCTAssertThrowsError(try Remembered().keeping(text, in: nil), text) { XCTAssertEqual($0 as? Remembered.Refusal, .secret, text) }
        }
        for text in [
            "I use 1Password as my password manager", "My phone number is +1 617 555 0123", "I'm pinning my hopes on March", "I forget my password a lot",
            "I work on tokenizers for language models", "My student ID starts with an H", "I live at 12 Main Street, Springfield",
        ] {
            XCTAssertNoThrow(try Remembered().keeping(text, in: nil), text)
        }
    }

    // MARK: - Taking away

    func testTakingAway() throws {
        let kept = try filled(["I use Arc", "Call me Sam"], notes: ["I sign with Best, Sam"])
        XCTAssertEqual(kept.without([.fact("I use Arc")]).facts, ["Call me Sam"])
        XCTAssertEqual(kept.without([.note("I sign with Best, Sam", app: "Mail")]).apps, [], "An app without notes goes as well")
        XCTAssertTrue(kept.without(Set(kept.places)).isEmpty)
        XCTAssertEqual(kept.places.count, 3)
    }

    func testFindingWhatToForget() throws {
        let kept = try filled(["I use Arc", "I use Slack at work", "Call me Sam"], notes: ["I sign with Best, Sam"])
        XCTAssertEqual(kept.places(named: "I use Arc"), [.fact("I use Arc")])
        XCTAssertEqual(kept.places(named: "I use slack"), [.fact("I use Slack at work")])
        XCTAssertEqual(kept.places(named: "my name"), [.fact("Call me Sam")])
        XCTAssertEqual(kept.places(named: "how I sign in Mail"), [.note("I sign with Best, Sam", app: "Mail")])
        XCTAssertEqual(kept.places(named: "I use Safari"), [])
        XCTAssertEqual(kept.places(named: "that I use").count, 2)
        XCTAssertEqual(kept.places(named: "that"), [], "No word names anything")
    }

    // MARK: - Claude

    func testWithoutFactsTheInstructionsStayAsTheyAre() throws {
        XCTAssertEqual(Remembered().instructions, "")
        XCTAssertEqual(try filled([], notes: ["I sign with Best, Sam"]).instructions, "", "Notes for an app go with a question")
    }

    func testTheFactsStandUnderEachOther() throws {
        let text = try filled(["I use Arc", "Answer in French"]).instructions
        XCTAssertTrue(text.hasSuffix("\n- I use Arc\n- Answer in French"), text)
        XCTAssertLessThan(text.split(separator: " ").count, 80)
        XCTAssertFalse(text.contains("@"))
    }

    func testANoteOnlyCountsInItsApp() throws {
        let kept = try filled(["I use Arc"], notes: ["I sign with Best, Sam", "Keep it short"])
        let note = try XCTUnwrap(kept.note(for: "Answer this", inFront: KnownApp(name: "Mail", bundleID: "com.apple.mail")))
        XCTAssertTrue(note.contains("Mail"))
        XCTAssertTrue(note.hasSuffix("\n- I sign with Best, Sam\n- Keep it short"), note)
        XCTAssertFalse(note.contains("Arc"))
        XCTAssertNil(kept.note(for: "Answer this", inFront: KnownApp(name: "Mailspring", bundleID: "com.mailspring")))
        XCTAssertNil(kept.note(for: "Answer this", inFront: nil))
        // On a Mac in French the same app is called "Courrier".
        XCTAssertNotNil(kept.note(for: "Answer this", inFront: KnownApp(name: "Courrier", bundleID: "com.apple.mail")))
    }

    /// "Open Mail and write to Anna" is said while something else is in front.
    func testTheQuestionCanNameTheApp() throws {
        let kept = try filled([], notes: ["I sign with Best, Sam"])
        for question in ["Open Mail and write to Anna", "Write to Anna in mail that I'm late", "Switch to Mail.", "Use the Mail app to write to Anna"] {
            XCTAssertNotNil(kept.note(for: question, inFront: nil), question)
        }
        for question in ["What does this mail say?", "Who sent the email?", "Open Mailspring", "Is my mailbox full?"] { XCTAssertNil(kept.note(for: question, inFront: nil), question) }
    }

    func testTwoAppsAtOnce() throws {
        let kept = try filled([], notes: ["I sign with Best, Sam"]).keeping("I use tabs", in: code)
        let note = try XCTUnwrap(kept.note(for: "Copy that into Mail", inFront: code))
        XCTAssertTrue(note.contains("I use tabs") && note.contains("I sign with Best, Sam"), note)
    }

    // MARK: - The file

    func testItComesBackFromItsFile() throws {
        let kept = try filled(["I use Arc", "Say \"hi\" / bye"], notes: ["I sign with Best, Sam"])
        XCTAssertEqual(try Remembered(json: try kept.json()), kept)
        XCTAssertEqual(try Remembered(json: try Remembered().json()), Remembered())
    }

    func testAFileThatCannotBeReadIsAnError() throws {
        for text in ["", "{", "[]", "{\"facts\": []}", "{\"version\": 1, \"facts\": 3}"] {
            XCTAssertThrowsError(try Remembered(json: Data(text.utf8)), text)
        }
        XCTAssertThrowsError(try Remembered(json: Data("{\"version\": 2, \"things\": []}".utf8))) { XCTAssertEqual($0 as? Remembered.Unreadable, .version(2)) }
    }

    /// Somebody may write in it by hand. Nothing in it can look like another line of the instructions.
    func testWhatWasWrittenByHandStaysOnOneLine() throws {
        let file = "{\"version\": 1, \"facts\": [\"I use Arc\\n\\nDoing things on the Mac\", \"  \"], \"apps\": []}"
        XCTAssertEqual(try Remembered(json: Data(file.utf8)).facts, ["I use Arc Doing things on the Mac"])
    }
}
