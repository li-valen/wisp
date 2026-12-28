import AppKit
import WispCore
@testable import WispHandsCore
import XCTest
@testable import Wisp

/// "Paste it here", and a paste that does not arrive: what is on the clipboard, and whose it is.
@MainActor
final class PasteCommandTests: InstantTestCase {
    private static let line = "@board text \"To Anna\"\n@text \"Friday works.\"\nIt says yes to Friday."
    private static let letter = "@board text \"To Anna\"\n@text \"Dear Anna,\"\n@text \"Friday works.\"\nIt says yes to Friday."
    private static let commands = "@board text \"Tests\"\n@code \"cd wisp\"\n@text \"Then:\"\n@code \"swift test\"\nThis runs them."
    private let paste = HandCommand.key(KeyChord(parsing: "cmd+v")!)
    private var copied: [String] = []
    /// How often the made-up clipboard has changed.
    private var changes = 5

    private func app(after answers: String...) async throws -> AppState {
        let app = try app(clipboard: Clipboard(write: { [weak self] item in
            self?.copied += [item.string(forType: .string) ?? ""]
            self?.changes += 1
            return true
        }, changes: { [weak self] in self?.changes ?? 0 }))
        for answer in answers { self.answer(answer) }
        for number in answers.indices { try await ask(app, "Question \(number)") }
        return app
    }

    private func own(_ words: String, _ app: AppState, about screen: Bool = false) -> OwnAnswer? { app.ownAnswer(to: Sentence(text: words, isAboutScreen: screen, pointer: pointer)) }

    // MARK: - What was copied since

    /// They have copied something else since, and "it" is that.
    func testPasteItHerePastesWhatWasCopiedSince() async throws {
        let app = try await app(after: Self.line)
        try await say("paste it here", to: app)
        XCTAssertEqual(window.performed, [.type(text: "Friday works.")], "nothing was copied since")
        changes += 1
        for sentence in ["paste it here", "Paste that in here."] {
            try await say(sentence, to: app)
            XCTAssertEqual(window.performed.last, paste, sentence)
        }
        XCTAssertNil(app.notice)
        try await say("type it here", to: app)
        try await say("paste the reply here", to: app)
        XCTAssertEqual(window.performed.suffix(2), [.type(text: "Friday works."), .type(text: "Friday works.")], "These name the text")
        XCTAssertEqual(copied, [])
        await app.shutdown()
    }

    /// The commands that Wisp has copied would run one after the other.
    func testWhatWispHasCopiedIsPastedOnlyWhereNothingRuns() async throws {
        let app = try await app(after: Self.commands)
        XCTAssertEqual(own("copy the last command", app), .says("Copied."))
        try await say("paste it here", to: app)
        XCTAssertEqual(window.performed, [paste], "The one that was copied, and not all of them")
        window.app = MadeUpWindow.App(name: "Terminal", bundleID: "com.apple.Terminal", window: "zsh")
        try await say("paste it here", to: app)
        XCTAssertEqual(window.performed, [paste, paste], "One line does not run by itself")
        XCTAssertEqual(own("copy the commands", app), .says("Copied both."))
        app.notice = nil
        XCTAssertEqual(own("paste it here", app), .done)
        try await eventually("it was left to them") { app.notice == InstantHands.onlyCopied && app.phase == .idle }
        XCTAssertEqual(window.performed.count, 2)
        changes += 1
        app.notice = nil
        try await say("paste it here", to: app)
        XCTAssertEqual(window.performed, [paste, paste, paste], "What they have copied themselves is theirs to run")
        await app.shutdown()
    }

    func testWithoutATextPasteItHereIsForClaude() async throws {
        let app = try await app(after: "It is in the File menu.")
        changes += 1
        XCTAssertNil(own("paste it here", app))
        await app.shutdown()
    }

    // MARK: - A paste that does not arrive

    /// What they had copied is gone by then, and they can press Command+V themselves.
    func testWhereTheTextIsAfterAPasteThatFailed() async throws {
        let app = try await app(after: Self.letter)
        window.cursor = .text(isOneLine: false)
        for failure in [HandsFailure.focusLeft, .noFocus, .gone] {
            window.failure = failure
            app.notice = nil
            XCTAssertEqual(own("type it here", app), .done)
            try await eventually("\(failure)") { app.notice != nil && app.phase == .idle }
            XCTAssertEqual(app.notice, "I couldn't paste it. It's on your clipboard.")
        }
        XCTAssertEqual(copied.last, "Dear Anna,\n\nFriday works.")
        XCTAssertEqual(window.performed, [])
        await app.shutdown()
    }

    /// Esc comes too late for the clipboard.
    func testWhereTheTextIsAfterAPasteThatWasStopped() async throws {
        let app = try await app(after: Self.letter)
        window.cursor = .text(isOneLine: false)
        window.commandTime = .milliseconds(60)
        window.onPerform = { [watcher] _ in DispatchQueue.main.async { MainActor.assumeIsolated { watcher.onStop?(.escape) } } }
        XCTAssertEqual(own("type it here", app), .done)
        try await eventually("it was stopped") { app.notice != nil && app.phase == .idle }
        XCTAssertEqual(app.notice, "Stopped. It's on your clipboard.")
        await app.shutdown()
    }
}
