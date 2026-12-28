import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// The person goes on with something else while Wisp does what they have asked for.
@MainActor
final class BesideTogetherTests: HandsTestCase {
    private let hands = TwoApps()

    private func opened(hearing words: String? = nil) throws -> AppState {
        var script = SpokenScript()
        if let words { (script, script.finalText) = (EarlyTestCase.script(words), words) }
        let app = try app(hands, hearing: script)
        app.drawings.frontApp = { [hands] in hands.pid }
        app.defaults.set(true, forKey: AppState.stopHintKey)
        return app
    }

    private func done(_ count: Int, _ app: AppState) async throws {
        try await eventually("\(count) were done") { self.hands.performed.count == count && app.phase == .idle && app.commandAtWork == nil }
    }

    // MARK: - Short commands

    func testATextGoesToTheAppInWhichItWasAskedFor() async throws {
        let app = try opened()
        app.ask("type hello there")
        hands.personGoes(to: TwoApps.list)
        try await done(1, app)
        XCTAssertEqual(hands.places, [100])
        app.ask("type hello there")
        try await done(2, app)
        XCTAssertEqual(hands.places, [100, 200], "Now they have asked in Notes")
        await app.shutdown()
    }

    /// The last words are still being recognized, and they are in Notes already.
    func testSoDoesOneThatWasSaid() async throws {
        let app = try opened(hearing: "type hello there")
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        hands.personGoes(to: TwoApps.list)
        try await done(1, app)
        XCTAssertEqual(hands.places, [100])
        await app.shutdown()
    }

    /// Where the cursor is by now, it was not meant for.
    func testHereIsNotWhereTheyHaveGoneSince() async throws {
        answer("Friday works.")
        let app = try opened()
        try await ask(app, "Write a reply to Anna")
        app.ask("type your answer here")
        hands.personGoes(to: TwoApps.list)
        try await eventually("they are told") { app.notice == InstantHands.withoutCursor }
        XCTAssertEqual(hands.performed, [])
        app.ask("type your answer here")
        try await done(1, app)
        XCTAssertEqual(hands.places, [200])
        await app.shutdown()
    }

    /// Command+Z would take back their own last words in the other app.
    func testUndoThatIsNoKeyInAnotherApp() async throws {
        let app = try opened()
        app.ask("type hello there")
        try await done(1, app)
        XCTAssertFalse(app.isUndoElsewhere(Sentence(text: "Undo that")))
        hands.personGoes(to: TwoApps.list)
        XCTAssertTrue(app.isUndoElsewhere(Sentence(text: "Undo that")))
        XCTAssertFalse(app.isUndoElsewhere(Sentence(text: "Undo")), "That is always about the app in front")
        await app.shutdown()
    }

    /// A task leaves it open for somebody who is typing in it. But these keys are for the app in front.
    func testThePanelGoesBeforeAShortCommandAndNotBeforeATask() async throws {
        let app = try opened()
        var commands = 0
        app.onCommand = { [hands] in commands += hands.performed.isEmpty ? 1 : 10 }
        app.ask("press command N")
        try await done(1, app)
        XCTAssertEqual(commands, 1)
        answer("Sure.\n@do key cmd+n\n@do done \"There.\"")
        try await ask(app, "Make a new message, and look what is in it")
        XCTAssertEqual(commands, 1)
        await app.shutdown()
    }

    func testNobodyIsKeptWaitingForAShortCommandForLong() async throws {
        let app = try opened()
        hands.needsHands(1_000)
        let begin = ContinuousClock.now
        app.ask("press command N")
        try await eventually("they are told", within: 8) { app.notice != nil && app.phase == .idle }
        XCTAssertEqual(app.notice, "You were busy somewhere else, so I left it.")
        XCTAssertLessThan(begin.duration(to: .now), .seconds(5))
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    /// While a step may use the real mouse, the boards let it through, and not a moment longer.
    func testBoardsLetThroughOnlyWhileAStepIsUnderWay() async throws {
        hands.slows = { _ in .milliseconds(300) }
        let app = try opened()
        app.ask("scroll down")
        try await eventually("it scrolls") { app.drawings.isLending }
        XCTAssertTrue(app.drawings.isActing, "Escape belongs to the app in front")
        try await done(1, app)
        XCTAssertFalse(app.drawings.isLending || app.drawings.isActing)
        app.ask("open github.com")
        try await eventually("it opens") { self.hands.performed.count == 2 }
        XCTAssertFalse(app.drawings.isLending, "Stop has to take a click while an app starts")
        try await done(2, app)
        await app.shutdown()
    }

    // MARK: - What they hear and see

    func testWhereAnAppIsCanBeHeardWhileTheCompanionIsHidden() async throws {
        for isHidden in [false, true] {
            answer("Sure.\n@do open \"Notes\"\n@do done \"It is open.\"")
            hands.slows = { [hands] _ in
                hands.personTypes()
                return .zero
            }
            let app = try opened()
            app.isHidden = isHidden
            let before = heard.all.count
            app.ask("Open Notes for my list, please, and tell me when it is there")
            hands.personTypes()
            try await finish(app)
            XCTAssertEqual(app.notice, "It is open. Notes is behind your window.")
            XCTAssertEqual(heard.all.dropFirst(before).contains("Notes is behind your window."), isHidden)
            await app.shutdown()
            StubAPI.reset()
        }
    }
}
