import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions with a list of questions in the folder of the test. No window is opened, and nothing is really done or copied.
@MainActor
class DiaryTestCase: HandsTestCase {
    var questionsFolder: URL { folder.appending(path: "questions", directoryHint: .isDirectory) }
    var boardsFolder: URL { folder.appending(path: "boards", directoryHint: .isDirectory) }
    private(set) var copied: [String] = []

    /// - Parameter keeps: What the switch is when Wisp starts. Nil leaves it as it was.
    func app(_ hands: NotedHands = NotedHands(), keeps: Bool? = nil, hearing script: SpokenScript = SpokenScript(), pages: any PageReading = NoPages()) async throws -> AppState {
        let defaults = try settings()
        if let keeps { defaults.set(keeps, forKey: Diary.switchKey) }
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }
            ),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }), tutor: Tutor(window: { 7 }),
            shelf: BoardShelf(folder: boardsFolder), diary: Diary(folder: questionsFolder),
            clipboard: Clipboard(write: { [weak self] item in
                self?.copied += [item.string(forType: .string) ?? ""]
                return true
            }),
            hands: { hands.tools }, pages: pages,
            confirmRisk: { [weak self] _, _ in
                self?.onAsked()
                return self?.saysYes ?? false
            }
        ), defaults: defaults)
        if app.diary.isOn { try await eventually("the questions were read") { app.diary.isLoaded } }
        try await eventually("the boards were read") { app.shelf.isLoaded }
        return app
    }

    /// What Claude writes from here on, one reply for each question. `answer` starts from the first question of the test each time.
    func script(_ replies: String...) {
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
    }

    /// Asks for two steps and stops in the middle of the second one.
    /// - Parameter reply: Ends with a step that presses a key, which then takes half a minute.
    func stop(
        _ app: AppState, _ hands: NotedHands, _ question: String, answering reply: String, by stop: @MainActor (AppState) -> Void = { $0.cancel() }
    ) async throws {
        hands.slows = { if case .key = $0 { .seconds(30) } else { .zero } }
        let before = hands.performed.count
        script(reply)
        app.ask(question)
        try await eventually("it acts") { hands.performed.count == before + 2 }
        stop(app)
    }

    /// Whether Claude got these words with the last question.
    func assertPrompt(has words: String, line: UInt = #line) throws {
        let prompt = try sent(StubAPI.questions.count - 1).prompt
        XCTAssertTrue(prompt.contains(words), prompt, line: line)
    }

    func assertPrompt(lacks words: String, line: UInt = #line) throws {
        let prompt = try sent(StubAPI.questions.count - 1).prompt
        XCTAssertFalse(prompt.contains(words), prompt, line: line)
    }

    /// An answer that goes on for half a minute, so that a busy Mac cannot be done with it before a test cuts it off.
    func answerSlowly() {
        (StubAPI.answer, StubAPI.pace) = (["First this. "] + Array(repeating: "Then that. ", count: 100) + ["And then the rest."], 0.3)
    }

    /// Quits Wisp and starts it again.
    func restart(_ app: AppState, _ hands: NotedHands = NotedHands()) async throws -> AppState {
        await app.shutdown()
        return try await self.app(hands)
    }

    func files() throws -> [String] {
        guard FileManager.default.fileExists(atPath: questionsFolder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: questionsFolder.path).sorted()
    }

    /// The text of the file, once everything is written.
    func file(_ app: AppState, _ name: String = "questions.json") async throws -> String {
        await app.diary.settle()
        return try String(contentsOf: questionsFolder.appending(path: name), encoding: .utf8)
    }

    /// Puts questions there that were asked before Wisp was started.
    func write(_ entries: [DiaryEntry], note: String? = nil, to name: String = "questions.json") throws {
        let book = entries.reduce(DiaryBook()) { $0.adding($1, note: note) }
        try FileManager.default.createDirectory(at: questionsFolder, withIntermediateDirectories: true)
        try book.json().write(to: questionsFolder.appending(path: name))
    }

    static func entry(_ question: String, _ answer: String? = "Yes.", hoursAgo hours: Double = 0, steps: [DiaryEntry.Step] = [], ending: DiaryEntry.Ending = .answered) -> DiaryEntry {
        DiaryEntry(date: .now.addingTimeInterval(-3600 * hours), question: question, answer: answer, steps: steps, ending: ending)
    }
}
