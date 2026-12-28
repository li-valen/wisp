import XCTest
@testable import WispCore

/// Notes that only count in one app, and which questions are about it.
final class RememberedAppsTests: XCTestCase {
    private let mail = RememberWordsTests.mail, code = RememberWordsTests.code.called("VS Code"), chrome = KnownApp(name: "Google Chrome", bundleID: "com.google.Chrome")
    private let notes = KnownApp(name: "Notes", bundleID: "com.apple.Notes")

    private func filled(_ facts: [String], notes: [String] = [], in app: KnownApp? = nil) throws -> Remembered {
        let withFacts = try facts.reduce(Remembered()) { try $0.keeping($1, in: nil) }
        return try notes.reduce(withFacts) { try $0.keeping($1, in: app ?? mail) }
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
        for question in ["What does this mail say?", "Who sent the email?", "Open Mailspring", "Is my mailbox full?"] {
            XCTAssertNil(kept.note(for: question, inFront: nil), question)
        }
    }

    func testTwoAppsAtOnce() throws {
        let kept = try filled([], notes: ["I sign with Best, Sam"]).keeping("I use tabs", in: code)
        let note = try XCTUnwrap(kept.note(for: "Copy that into Mail", inFront: code))
        XCTAssertTrue(note.contains("I use tabs") && note.contains("I sign with Best, Sam"), note)
    }

    // MARK: - All that people call an app

    private func assertNamed(_ app: KnownApp, in questions: [String], notIn others: [String] = [], line: UInt = #line) throws {
        let kept = try filled([], notes: ["A note"], in: app)
        for question in questions { XCTAssertNotNil(kept.note(for: question, inFront: nil), question, line: line) }
        for question in others { XCTAssertNil(kept.note(for: question, inFront: nil), question, line: line) }
    }

    /// Nobody says "Google Chrome", and the note has to be there for the very first step.
    func testAnAppIsKnownByTheNamePeopleUse() throws {
        try assertNamed(
            chrome, in: ["Open Chrome and look for flights", "Open Google Chrome and look for flights", "Look for flights in chrome"],
            notIn: ["Clean the chrome on this picture"]
        )
        try assertNamed(
            RememberWordsTests.word, in: ["Open Word and write a letter", "Open Microsoft Word", "Write it in Word"],
            notIn: ["Say it in one word", "What is in word two?"]
        )
        try assertNamed(
            RememberWordsTests.code, in: ["Open VS Code and write a loop", "Open Visual Studio Code", "Open vs code"],
            notIn: ["Write code", "Open the code"]
        )
        try assertNamed(
            KnownApp(name: "Final Cut Pro", bundleID: "com.apple.FinalCut").called("the cutter"), in: ["Open the cutter", "Open Final Cut Pro"],
            notIn: ["Open Pro Tools"]
        )
    }

    func testAnEverydayWordIsNoApp() throws {
        try assertNamed(
            notes, in: ["Open Notes", "open notes and write a list", "Put these lines into Notes", "Go to Notes"],
            notIn: ["Turn these lines into notes", "Explain it with notes", "Take notes"]
        )
    }

    /// The signature is needed for these, and no app is named.
    func testAMailIsAboutMail() throws {
        try assertNamed(
            mail, in: [
                "Mail Anna that I'm late", "Email Anna", "Write an email to Anna", "Can you send Anna a mail", "Draft an e-mail to my boss",
                "Open Safari, then write a mail to Anna",
            ],
            notIn: ["Who sent the email?", "What does this mail say?", "Is my mailbox full?", "What is a chain letter?"]
        )
        try assertNamed(notes, in: [], notIn: ["Write an email to Anna"])
    }

    /// Whoever says "VS Code" later on is understood from then on, and the file knows it, too.
    func testWhatThePersonCallsAnAppIsKept() throws {
        let kept = try filled([], notes: ["I use tabs"], in: RememberWordsTests.code).keeping("Explain errors", in: code)
        XCTAssertEqual(kept.apps.map(\.app.said), ["VS Code"])
        XCTAssertEqual(try Remembered(json: try kept.json()), kept)
        let old = #"{"version": 1, "facts": [], "apps": [{"name": "Mail", "bundleID": "com.apple.mail", "notes": ["A note"]}]}"#
        XCTAssertEqual(try Remembered(json: Data(old.utf8)).apps.first?.app, mail, "A file without it is fine")
    }
}
