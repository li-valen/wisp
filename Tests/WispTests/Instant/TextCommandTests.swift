import AppKit
import WispCore
@testable import WispHandsCore
import XCTest
@testable import Wisp

/// "Type see you at five".
@MainActor
final class TextCommandTests: InstantTestCase {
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
