import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Notes that only count in one app: when they go along, and that nobody looks for apps as long as there are none.
@MainActor
final class MemoryAppTests: MemoryTestCase {
    private static let note = "- I sign with Best, Sam"

    private func appWithNote(hands: NotedHands = NotedHands()) async throws -> AppState {
        let app = try app(hands: hands)
        let words = try await say("Remember that in Mail I sign with Best, Sam", to: app)
        XCTAssertEqual(words, "Okay, in Mail you sign with Best, Sam.")
        return app
    }

    func testANoteOnlyGoesAlongInItsApp() async throws {
        let app = try await appWithNote()
        XCTAssertFalse(app.system.contains("Best, Sam"), "The instructions stay the same for all other apps")
        try await say("What is this?", to: app)
        XCTAssertFalse(try sent(0).prompt.contains("Best, Sam"))
        front = Self.mail
        try await say("Answer this one", to: app)
        let prompt = try sent(1).prompt
        XCTAssertTrue(prompt.contains(Self.note) && prompt.hasSuffix("\n\nAnswer this one"), prompt)
        front = nil
        try await say("And now?", to: app)
        XCTAssertFalse(try sent(2).prompt.contains("Best, Sam"))
        await app.shutdown()
    }

    func testTheQuestionCanNameTheApp() async throws {
        let app = try await appWithNote()
        try await say("Open Mail and write to Anna", to: app)
        XCTAssertTrue(try sent(0).prompt.contains(Self.note))
        await app.shutdown()
    }

    /// macOS calls it Google Chrome, and nobody else does.
    func testTheNoteComesWithTheNameThatPeopleUse() async throws {
        let app = try app()
        let words = try await say("Remember that in Chrome I use the work profile", to: app)
        XCTAssertEqual(words, "Okay, in Google Chrome you use the work profile.")
        await app.shutdown()
        let later = try self.app()
        try await say("Open Chrome and look for flights", to: later)
        XCTAssertTrue(try sent(0).prompt.contains("- I use the work profile"), "With the first question, before any step is written")
        try await say("Turn the mail into notes", to: later)
        XCTAssertFalse(try sent(1).prompt.contains("- I use the work profile"))
        await later.shutdown()
    }

    /// Claude opens Mail by itself. The note comes with the first look at it, and with each one after that.
    func testInTheMiddleOfATaskTheNoteComesWithItsApp() async throws {
        let app = try await appWithNote()
        answer("Sure.\n@do key cmd+n\n", "@do key cmd+m\n", "@do done \"It is written.\"")
        try await say("Tell Anna that I'm late", to: app)
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertFalse(try sent(0).prompt.contains(Self.note), "Safari was in front")
        for index in 1 ... 2 {
            let prompt = try sent(index).prompt
            XCTAssertEqual(prompt.components(separatedBy: Self.note).count, 2, "once")
            XCTAssertTrue(prompt.contains("Steps: all done."), prompt)
        }
        await app.shutdown()
    }

    func testInTheMiddleOfATaskNothingIsSaidTwice() async throws {
        let app = try await appWithNote()
        front = Self.mail
        answer("Sure.\n@do key cmd+n\n", "@do done \"It is written.\"")
        try await say("Answer that I'm late", to: app)
        XCTAssertTrue(try sent(0).prompt.contains(Self.note))
        XCTAssertTrue(try sent(1).prompt.hasPrefix("Steps: all done."), "It is in the question, which goes along again")
        XCTAssertTrue(try sent(1).earlier.joined().contains(Self.note))
        await app.shutdown()
    }

    func testThisAppIsTheOneInFront() async throws {
        let app = try app()
        let words = try await say("Remember that in this app I use dark mode", to: app)
        XCTAssertEqual(words, "Okay, in Safari you use dark mode.")
        XCTAssertEqual(app.memory.kept.apps.first?.app, Self.safari)
        try await say("Forget that", to: app)
        XCTAssertTrue(app.memory.kept.isEmpty)
        front = nil
        let question = try await say("Remember that in this app I use dark mode", to: app)
        XCTAssertEqual(question, RememberReply.whichApp)
        XCTAssertTrue(app.memory.kept.isEmpty)
        await app.shutdown()
    }

    /// The pictures are of the moment when the keys went up, and so is the app.
    func testTheAppIsTheOneOfThePictures() async throws {
        let app = try await appWithNote()
        front = Self.mail
        let screens = try await app.captureScreens()
        front = Self.safari
        XCTAssertNotNil(app.memoryNote(for: "Answer this", on: screens))
        let sharper = await screens.sharpened(upTo: 2000)
        XCTAssertNotNil(app.memoryNote(for: "Answer this", on: sharper), "also with the sharp picture for a proof")
        await app.shutdown()
    }

    func testWithoutNotesNobodyLooksForApps() async throws {
        let app = try app()
        try await say("Remember that I use Arc", to: app)
        try await say("What is this?", to: app)
        XCTAssertEqual(appLookups, 0)
        await app.shutdown()
    }

    /// All that this adds to a question between the last word and Claude.
    func testAQuestionGetsNoSlower() async throws {
        let app = try await appWithNote()
        for number in 1 ... 9 {
            for note in 1 ... 5 { try app.memory.keep("Note \(note)", in: KnownApp(name: "App \(number)", bundleID: "app.\(number)")) }
        }
        for number in 1 ... 12 { try app.memory.keep("Fact \(number)", in: nil) }
        let question = "Can you explain the second line again, but slower and with an example from the lecture notes?"
        func workOut() {
            XCTAssertNil(app.memoryAnswer(to: Sentence(text: question)))
            XCTAssertNil(app.memoryNote(for: question, on: []))
            XCTAssertNotEqual(app.memory.instructions, "")
        }
        workOut()
        let time = ContinuousClock().measure { for _ in 0 ..< 50 { workOut() } }
        XCTAssertLessThan(time / 50, .milliseconds(2))
        print("Looked through the memory in \(time / 50)")
        await app.shutdown()
    }
}
