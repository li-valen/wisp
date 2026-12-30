import WispCore
import WispVisuals
import XCTest
@testable import Wisp

/// What an installed Wisp has written is found by its name. With another one, somebody's shortcut, voice, boards and key would be gone after an update, and nothing
/// would say why. So all names stand here once more, as they are in the files.
@MainActor
final class SavedNamesTests: TogetherTestCase {
    func testTheSwitches() {
        XCTAssertEqual(
            Switch.allCases.map(\.rawValue),
            ["sounds", "speakAnswers", "captions", "drawings", "keepBoards", "hintsFirst", "askBeforeRisky", "watchTasks", "headStart", "lookAlong", "lookForUpdates"], "A new one goes behind these"
        )
        XCTAssertEqual([Diary.switchKey, Door.switchKey, MotionSetting.key], ["keepQuestions", "letClaudeCodeIn", "motion"])
        XCTAssertEqual([AppState.boardFolderKey, AppState.stopHintKey, ShortcutStore.defaultsKey], ["boardFolder", "hasShownHowToStop", "talkShortcut"])
    }

    /// As an earlier Wisp has left them.
    func testTheSettingsOfAnEarlierWispAreRead() async throws {
        let defaults = try settings()
        for (name, value) in [
            "voice": "af_bella", "voiceSpeed": 1.3, "model": "claude-opus-5-6", "listensFor": "da", "microphone": "studio", "microphoneName": "Studio Mic", "connection": "apiKey", "hasTakenPicture": true,
        ] as [String: Any] { defaults.set(value, forKey: name) }
        defaults.set(Data(#"{"modifiers":["option"]}"#.utf8), forKey: "talkShortcut")
        XCTAssertEqual(VoiceStyle(from: defaults), VoiceStyle(name: .bella, speed: 1.3))
        XCTAssertEqual(EarChoice.saved(in: defaults), EarChoice(microphone: .init(id: "studio", name: "Studio Mic"), language: "da"))
        let app = try await wisp()
        XCTAssertEqual(app.model, .opus)
        XCTAssertEqual(app.connection.kind, .apiKey)
        XCTAssertEqual(app.shortcuts.shortcut, .rightOption)
        app.model = .haiku
        app.connector.choose(.plan)
        XCTAssertEqual([defaults.string(forKey: "model"), defaults.string(forKey: "connection")], ["claude-haiku-5-5", "plan"])
        await app.shutdown()
    }

    func testTheFilesAndTheKey() throws {
        let folder = URL.applicationSupportDirectory.path + "/Wisp/"
        XCTAssertEqual(
            [BoardShelf.standardFolder, Diary.standardFolder, Memory.standardFile, VoiceStore.standardFolder].map { $0.path }, ["boards", "questions", "memory.json", "voice"].map { folder + $0 }
        )
        // No test may ask for the person's own key, so this reads the file.
        let package = (0 ..< 4).reduce(URL(filePath: #filePath)) { file, _ in file.deletingLastPathComponent() }
        let keychain = try String(contentsOf: package.appending(path: "Sources/Wisp/KeychainStore.swift"), encoding: .utf8)
        for line in [#"service = "com.valen.wisp""#, #"account = "anthropic-api-key""#] { XCTAssertTrue(keychain.contains(line), line) }
    }
}
