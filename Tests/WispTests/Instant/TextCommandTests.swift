import AppKit
import WispCore
@testable import WispHandsCore
import XCTest
@testable import Wisp

/// "Type see you at five", "copy your answer", "type your answer here", "type it here".
@MainActor
final class TextCommandTests: InstantTestCase {
    private static let line = "@board text \"To Anna\"\n@text \"Friday works.\"\nIt says yes to Friday."
    private static let letter = "@board text \"To Anna\"\n@text \"Dear Anna,\"\n@text \"Friday works.\"\nIt says yes to Friday."
    private static let command = "@board text \"Tests\"\n@text \"Run all tests:\"\n@code \"swift test\"\nThis runs them."
    private static let commands = "@board text \"Tests\"\n@code \"cd wisp\"\n@code \"swift test\"\nThis runs them."
    private let paste = HandCommand.key(KeyChord(parsing: "cmd+v")!)
    private var copied: [String] = []

    private func app(after answers: String...) async throws -> AppState {
        let app = try app(clipboard: Clipboard(write: { [weak self] item in
            self?.copied += [item.string(forType: .string) ?? ""]
            return true
        }))
        for answer in answers { self.answer(answer) }
        for number in answers.indices { try await ask(app, "Question \(number)") }
        return app
    }

    // MARK: - Word for word

    func testWordsGoWhereTheCursorIs() async throws {
        let app = try await app()
        try await say("Type see you at five.", to: app)
        app.ask("type See you at five.")
        try await eventually("it was typed") { self.window.performed.count == 2 && !app.drawings.isActing }
        XCTAssertEqual(window.performed, [.type(text: "see you at five"), .type(text: "See you at five.")], "A typed full stop is meant")
        XCTAssertNil(app.notice)
        XCTAssertEqual([StubAPI.questions.count, heard.all.count, copied.count], [0, 0, 0])
        XCTAssertNil(app.hands.log.note, "It is no step of a task")
        await app.shutdown()
    }

    /// What was typed is nobody's business afterwards, also when it did not work.
    func testTheTextIsNowhereAfterwards() async throws {
        let app = try await app()
        for (failure, words) in [(HandsFailure.noFocus, InstantHands.withoutCursor), (.passwordField, "Passwords are yours to type."), (.focusLeft, "The cursor went elsewhere, so only a part of it is there.")] {
            window.failure = failure
            try await say("type tiger 42", to: app)
            try await eventually(words) { app.notice == words && app.phase == .idle }
        }
        XCTAssertFalse(([app.notice ?? "", app.lastReply, app.lastQuestion, app.typed.text] + heard.all).contains { $0.contains("tiger") })
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "again", pointer: pointer)), "and it is not kept for that either")
        await app.shutdown()
    }

    func testADescriptionAndACircledFieldAreForClaude() async throws {
        let app = try await app()
        for sentence in ["Type a reply to Anna", "type the date", "type hello and send it"] { XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), sentence) }
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "type hello", isAboutScreen: true, pointer: pointer)), "It belongs into what was circled")
        XCTAssertEqual(window.performed, [])
        await app.shutdown()
    }

    // MARK: - Copying

    func testTheLastAnswerIsCopied() async throws {
        let app = try await app(after: "It is in the File menu.")
        try await ask(app, "Copy your answer")
        try await ask(app, "copy what you just said")
        XCTAssertEqual(copied, ["It is in the File menu.", "It is in the File menu."])
        XCTAssertEqual(heard.all.last, "Copied.")
        XCTAssertEqual(app.lastReply, "It is in the File menu.", "What Wisp says by itself is no answer")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Copy that")), "That can be anything on the screen")
        await app.shutdown()
    }

    /// The sentence about it is not what they want to have.
    func testATextOnABoardIsTheAnswer() async throws {
        let app = try await app(after: Self.line)
        XCTAssertNil(app.copyLastAnswer())
        XCTAssertEqual(copied, ["Friday works."])
        app.drawings.close(app.drawings.boards[0].id)
        XCTAssertNil(app.copyLastAnswer())
        XCTAssertEqual(copied.last, "It says yes to Friday.", "Without the board there is only that")
        await app.shutdown()
    }

    func testWithoutAnAnswerItSaysSo() async throws {
        let app = try await app()
        for sentence in ["Copy your answer", "Type your answer here"] { XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), .says(AppState.withoutAnswer), sentence) }
        XCTAssertEqual(app.copyLastAnswer(), AppState.withoutAnswer)
        XCTAssertEqual(copied, [])
        await app.shutdown()
    }

    // MARK: - At the cursor

    func testOneLineIsTypedAndTheClipboardStays() async throws {
        let app = try await app(after: "It is in the File menu.", Self.line)
        try await say("type it here", to: app)
        app.drawings.close(app.drawings.boards[0].id)
        try await say("type your answer here", to: app)
        XCTAssertEqual(window.performed, [.type(text: "Friday works."), .type(text: "It says yes to Friday.")])
        XCTAssertEqual(copied, [])
        XCTAssertNil(app.notice)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    /// Typed, a line break is a press of Return, which sends in a chat.
    func testSeveralLinesArePasted() async throws {
        let app = try await app(after: Self.letter)
        window.cursor = .text(isOneLine: false)
        try await say("type it here", to: app)
        XCTAssertEqual(copied, ["Dear Anna,\n\nFriday works."])
        XCTAssertEqual(window.performed, [paste])
        XCTAssertEqual(app.notice, InstantHands.copiedAsWell)
        window.cursor = .text(isOneLine: true)
        try await say("type it here", to: app)
        XCTAssertEqual(window.performed.last, .type(text: "Dear Anna, Friday works."))
        XCTAssertEqual(copied.count, 1)
        await app.shutdown()
    }

    /// The clipboard must not be lost for nothing.
    func testNothingIsCopiedWhereItCannotGo() async throws {
        let app = try await app(after: Self.letter)
        for (place, words) in [(CursorPlace.elsewhere, InstantHands.withoutCursor), (.password, "Passwords are yours to type.")] {
            window.cursor = place
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: "type it here", pointer: pointer)), .done)
            try await eventually(words) { app.notice == words && app.phase == .idle }
        }
        XCTAssertEqual(copied, [])
        XCTAssertEqual(window.performed, [])
        await app.shutdown()
    }

    func testATerminalGetsOnlyTheCommand() async throws {
        let app = try await app(after: Self.command)
        window.app = MadeUpWindow.App(name: "Terminal", bundleID: "com.apple.Terminal", window: "zsh")
        try await say("type it here", to: app)
        XCTAssertEqual(window.performed, [.type(text: "swift test")])
        try await say("type the command", to: app)
        XCTAssertEqual(window.performed.last, .type(text: "swift test"))
        XCTAssertEqual(copied, [])
        await app.shutdown()
    }

    func testSeveralCommandsAreTheirsToPasteIntoATerminal() async throws {
        let app = try await app(after: Self.commands)
        window.app = MadeUpWindow.App(name: "Terminal", bundleID: "com.apple.Terminal", window: "zsh")
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "type it here", pointer: pointer)), .done)
        try await eventually("it was copied") { app.notice == InstantHands.onlyCopied && app.phase == .idle }
        XCTAssertEqual(copied, ["cd wisp\nswift test"])
        XCTAssertEqual(window.performed, [], "Each line would run")
        await app.shutdown()
    }

    /// "It" is then something on the screen, or on a board without a text.
    func testWithoutATextTypeItHereIsForClaude() async throws {
        let app = try await app(after: "It is in the File menu.")
        for sentence in ["type it here", "put that in there", "type the command"] { XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), sentence) }
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "type your answer here", isAboutScreen: true, pointer: pointer)), "Claude sees the field that was circled")
        await app.shutdown()
    }

    /// The one that is pointed at comes before the newest.
    func testTheTextThatIsPointedAtIsMeant() async throws {
        let app = try await app(after: Self.line, "@board text \"To Ben\"\n@text \"Monday works.\"\nAnd one for Ben.")
        let anna = try XCTUnwrap(app.drawings.boards.first { $0.board.title == "To Anna" })
        XCTAssertEqual(app.handedText(for: .text, pointingAt: anna)?.whole, "Friday works.")
        XCTAssertEqual(app.handedText(for: .answer)?.whole, "Monday works.")
        await app.shutdown()
    }

    /// The panel has the keyboard, so it has to be gone before anybody looks where the cursor is.
    func testTheButtonInThePanelPutsItIntoTheAppBehind() async throws {
        let app = try await app(after: Self.letter)
        window.cursor = .elsewhere
        app.onAct = { [window] in window.cursor = .text(isOneLine: false) }
        app.insertLastAnswer()
        try await eventually("it was pasted") { self.window.performed == [self.paste] && !app.drawings.isActing }
        XCTAssertEqual(copied.count, 1)
        await app.shutdown()
    }
}

/// "Mute", "volume 40", "a bit louder", on a device that is made up.
@MainActor
final class VolumeCommandTests: InstantTestCase {
    private final class Device: @unchecked Sendable {
        private let lock = NSLock()
        private var now: SoundLevel
        init(_ level: SoundLevel) { now = level }
        var level: SoundLevel { get { lock.withLock { now } } set { lock.withLock { now = newValue } } }
        var knob: SoundKnob { SoundKnob(level: { self.level }, turn: { self.level = $0; return true }) }
    }

    private func app(_ device: Device) throws -> AppState {
        let app = try app()
        app.instant.knob = device.knob
        return app
    }

    private func hear(_ sentence: String, _ words: String, in app: AppState) async throws {
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), .done, sentence)
        try await eventually("\(sentence): \(words)") { app.notice == words }
    }

    func testTheVolumeIsTurnedAndShown() async throws {
        let device = Device(SoundLevel(volume: 0.5, isMuted: false)), app = try app(device)
        for (sentence, words) in [
            ("volume 40", "Volume 40%"), ("volume up", "Volume 52%"), ("again", "Volume 64%"), ("a little more", "Volume 70%"), ("Mute", "Muted"), ("volume down a bit", "Muted"), ("unmute", "Volume 64%"), ("full volume", "Volume 100%"),
            ("a bit quieter", "Volume 94%"),
        ] { try await hear(sentence, words, in: app) }
        XCTAssertEqual(device.level, SoundLevel(volume: 0.94, isMuted: false))
        XCTAssertEqual(heard.all, [], "They hear it themselves")
        XCTAssertEqual(window.performed, [], "by no key")
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testADeviceWithoutAMuteSwitchGoesBackToWhereItWas() async throws {
        let device = Device(SoundLevel(volume: 0.7, isMuted: nil)), app = try app(device)
        try await hear("mute", "Volume 0%", in: app)
        try await hear("unmute", "Volume 70%", in: app)
        await app.shutdown()
    }

    func testADisplayWithoutAVolumeSaysSo() async throws {
        let app = try app()
        try await hear("volume 40", InstantHands.withoutVolume, in: app)
        try await eventually("it was said") { app.phase == .idle }
        XCTAssertEqual(heard.all, [InstantHands.withoutVolume])
        await app.shutdown()
    }

    /// Only looks. What it says has to agree with what decides whether answers are spoken.
    func testTheRealOutputCanBeRead() {
        let level = SoundOutput.level()
        if level.isMuted == true || level.volume == 0 { XCTAssertTrue(SoundOutput.isSilent()) }
        XCTAssertTrue((0 ... 1).contains(level.volume ?? 0))
        print("The sound output: volume \(level.volume.map { "\($0)" } ?? "cannot be changed"), mute \(level.isMuted.map { "\($0)" } ?? "cannot be changed")")
    }
}
