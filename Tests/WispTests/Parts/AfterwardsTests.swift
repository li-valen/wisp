import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// What is left of a question once it is over, failed or was none: its pictures are not, and its words are.
@MainActor
final class AfterwardsTests: PlanTestCase {
    /// Stands for everything that a picture keeps in memory.
    private final class Film: Sendable {}

    private final class Weak {
        weak var film: Film?
        init(_ film: Film) { self.film = film }
    }

    private var films: [Weak] = []

    override func setUp() async throws { StubAPI.reset() }

    override func tearDown() async throws {
        StubAPI.reset()
        try await super.tearDown()
    }

    private func app(_ script: SpokenScript = SpokenScript(), canSee: Bool = true) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let reader = PermissionReader(screen: { canSee }, microphone: { true }, speech: { true }, accessibility: { true })
        return AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: reader), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(find: { [unowned self] in shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        ), defaults: defaults)
    }

    private func shots() -> [Shot] {
        TwoDisplays.shots().map { shot in
            let film = Film()
            films += [Weak(film)]
            return Shot(displayFrame: shot.displayFrame, hidesWisp: true, take: shot.take, takeSharp: { _ in
                _ = film
                return try await shot.take()
            })
        }
    }

    private func hasFailed(_ app: AppState) -> Bool { if case .failed = app.phase { true } else { false } }

    private func fail(_ app: AppState, _ question: String) async throws {
        (StubAPI.answer, StubAPI.stop) = ([], nil)
        app.typed.text = question
        app.ask(try XCTUnwrap(app.typed.take()))
        try await eventually("it failed", within: 15) { hasFailed(app) }
        StubAPI.reset()
    }

    // MARK: Pictures

    /// Wisp may sit idle for the rest of the day after a question about something private.
    func testNothingKeepsThePicturesOnceTheAnswerIsOver() async throws {
        let app = try app()
        StubAPI.answer = ["@point 800 450 \"Save\"\n@circle 800 450 100 50 \"Here\"\nIt is up here."]
        app.ask("Where is Save?")
        try await eventually("it was answered") { app.phase == .idle && !app.lastReply.isEmpty }
        try await eventually("the pictures are gone") { films.allSatisfy { $0.film == nil } }
        XCTAssertEqual(films.count, 2)
        app.clearHistory()
        XCTAssertEqual(app.drawings.screens, [])
        await app.shutdown()
    }

    // MARK: A message that is there to be read

    func testAQuickTapLeavesTheReasonForAFailure() async throws {
        let app = try app()
        var opened = 0
        app.onDoublePress = { opened += 1 }
        try await fail(app, "Where is Save?")
        let message = app.phase
        for _ in 0 ..< 2 {
            app.beginListening()
            XCTAssertEqual(app.phase, .listening)
            try await Task.sleep(for: .milliseconds(50))
            app.finishListening()
            XCTAssertEqual(app.phase, message, "The panel opens to show it")
            try await Task.sleep(for: .milliseconds(60))
        }
        try await eventually("the panel opens") { opened == 1 }
        app.beginListening()
        app.abandonListening()  // another app's shortcut
        XCTAssertEqual(app.phase, message)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        try await eventually("a real question goes out") { app.lastReply == "From the API." && app.phase == .idle }
        await app.shutdown()
    }

    /// Marks go once the words of a question are known, and not because the keys were brushed or held.
    func testAQuickTapLeavesTheMarks() async throws {
        let app = try app()
        StubAPI.answer = ["@circle 800 450 100 50 \"Here\"\nIt is up here."]
        app.ask("Where is Save?")
        try await eventually("it was answered") { app.phase == .idle && !app.lastReply.isEmpty }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(60))
        app.finishListening()
        XCTAssertTrue(app.drawings.screens.hasMarks)
        XCTAssertEqual(app.phase, .idle)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(app.drawings.screens.hasMarks, "It could be about them")
        app.cancel()
        XCTAssertFalse(app.drawings.screens.hasMarks)
        await app.shutdown()
    }

    // MARK: A typed question

    func testATypedQuestionThatFailedIsInTheFieldAgain() async throws {
        let app = try app()
        try await fail(app, "Why does the third line follow from the second one?")
        XCTAssertEqual(app.typed.text, "Why does the third line follow from the second one?")
        app.ask(try XCTUnwrap(app.typed.take()))
        try await eventually("Return tries again") { app.lastReply == "From the API." && app.phase == .idle }
        XCTAssertEqual(app.typed.text, "")
        XCTAssertNil(app.typed.take(), "There is nothing to ask")
        await app.shutdown()
        let blind = try self.app(canSee: false)
        blind.typed.text = "Where is Save?"
        blind.ask(try XCTUnwrap(blind.typed.take()))
        XCTAssertTrue(hasFailed(blind))
        XCTAssertEqual(blind.typed.text, "Where is Save?", "Not only when the connection is lost")
        await blind.shutdown()
    }

    func testAQuestionOnlyComesBackWhenNothingWasAnsweredAndNothingNewWasTyped() async throws {
        let typed = TypedQuestion()
        typed.text = "one"
        XCTAssertEqual(typed.take(), "one")
        typed.text = "two"
        typed.failed()
        XCTAssertEqual(typed.text, "two", "This was typed meanwhile")
        XCTAssertEqual(typed.take(), "two")
        typed.answered()
        typed.failed()
        XCTAssertEqual(typed.text, "")

        // The answer broke off in the middle.
        let app = try app()
        (StubAPI.answer, StubAPI.stop) = (["It is up here. "], nil)
        app.typed.text = "Where is Save?"
        app.ask(try XCTUnwrap(app.typed.take()))
        try await eventually("it failed", within: 15) { hasFailed(app) }
        XCTAssertEqual(app.typed.text, "")
        // Whoever stops a question does not want it.
        (StubAPI.answer, StubAPI.pace) = (["Late."], 5)
        app.typed.text = "Where is Open?"
        app.ask(try XCTUnwrap(app.typed.take()))
        app.cancel()
        app.fail("The microphone did not work.")
        XCTAssertEqual(app.typed.text, "")
        await app.shutdown()
    }
}
