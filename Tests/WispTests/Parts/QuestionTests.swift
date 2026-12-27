import WispCore
import XCTest
@testable import Wisp

/// A whole question, from the key press to the voice, with every sense and Claude replaced.
@MainActor
final class QuestionTests: PlanTestCase {
    private final class Counter { var searches = 0 }

    private let counter = Counter()
    private var milestones: [Milestone] = []

    override func setUp() async throws {
        StubAPI.reset()
        milestones = []
        counter.searches = 0
    }

    private func app(_ script: SpokenScript = SpokenScript()) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        connector.choose(.apiKey)
        let frame = CGRect(x: 0, y: 0, width: 100, height: 80)
        let picture = SyntheticScreen.blank(PixelSize(width: 100, height: 80))
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted),
            dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { [counter] in
                    counter.searches += 1
                    return [Shot(displayFrame: frame, hidesWisp: true) { picture }]
                },
                displayFrames: { [frame] }, pointer: { .zero }
            )
        ), defaults: defaults)
        app.onMilestone = { [weak self] in self?.milestones += [$0] }
        return app
    }

    func testASpokenQuestionPassesEveryStageOnce() async throws {
        let app = try app()
        app.beginListening()
        XCTAssertEqual(app.phase, .listening)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(counter.searches, 1, "The displays are looked up while the user is talking")
        app.finishListening()
        try await eventually("it was answered") { app.lastReply == "From the API." && app.phase == .idle }
        XCTAssertEqual(counter.searches, 1)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(Set(milestones), [.released, .transcript, .pictures, .asked, .firstText, .firstSpeech])
        XCTAssertEqual(milestones.count, 6)
        await app.shutdown()
    }

    func testAQuickTapAsksNothing() async throws {
        let app = try app()
        app.beginListening()
        try await Task.sleep(for: .milliseconds(100))
        app.finishListening()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testNoWordsMeansNoRequest() async throws {
        let app = try app(SpokenScript(voiceEnds: .milliseconds(100), wordLag: .seconds(9), finalLag: .milliseconds(10), finalText: ""))
        app.beginListening()
        try await Task.sleep(for: .milliseconds(450))
        app.finishListening()
        try await eventually("it said so") { if case .failed = app.phase { true } else { false } }
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testATypedQuestionLooksForTheDisplaysItself() async throws {
        let app = try app()
        app.beginListening()
        app.ask("Where is Save?")
        try await eventually("it was answered") { app.lastReply == "From the API." }
        XCTAssertEqual(counter.searches, 2, "What was found for the abandoned press must not be used")
        await app.shutdown()
    }

    func testTheModelIsBalancedUntilTheUserPicksOne() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let first = try app()
        XCTAssertEqual(first.model, .sonnet)
        XCTAssertNil(defaults.string(forKey: "model"), "Only a choice is saved")
        first.model = .opus
        XCTAssertEqual(try app().model, .opus)
    }
}
