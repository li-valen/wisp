import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "New tab", "go back", "undo that" and "type hello" mean what they meant where they were said. The words are only known a moment after the keys are up, and
/// by then the person may be in another app, window or tab.
@MainActor
final class AskedInTests: HandsTestCase {
    private let hands = TwoApps()
    private var mail: pid_t { TwoApps.inbox.pid ?? 0 }
    private var notes: pid_t { TwoApps.list.pid ?? 0 }

    private func opened(hearing words: String) throws -> AppState {
        var script = EarlyTestCase.script(words)
        script.finalText = words
        let app = try app(hands, hearing: script)
        app.drawings.frontApp = { [hands] in hands.pid }
        app.defaults.set(true, forKey: AppState.stopHintKey)
        return app
    }

    /// They say it, and go to the other app as soon as the keys are up.
    private func say(in app: AppState, then place: WispHandsCore.FrontApp) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        hands.personGoes(to: place)
        try await finish(app)
        try await eventually("it is over") { app.commandAtWork == nil }
    }

    func testNewTabIsForTheBrowserInWhichItWasSaid() async throws {
        browsers = [mail: true, notes: false]
        let app = try opened(hearing: "New tab")
        try await say(in: app, then: TwoApps.list)
        XCTAssertEqual(hands.places, [mail])
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testGoBackIsNoKeyInAnAppThatIsNoBrowser() async throws {
        browsers = [mail: true, notes: false]
        answer("There is nothing to go back to.")
        hands.personGoes(to: TwoApps.list)
        let app = try opened(hearing: "Go back")
        try await say(in: app, then: TwoApps.inbox)
        XCTAssertEqual(hands.performed, [])
        XCTAssertEqual(StubAPI.questions.count, 1, "Claude can tell what they mean")
        await app.shutdown()
    }

    /// Command+Z in Notes would take back their own words there.
    func testUndoThatIsAboutTheAppInWhichItWasSaid() async throws {
        answer("I did nothing in Notes.")
        let app = try opened(hearing: "Undo that")
        app.ask("type hello there")
        try await eventually("typed") { self.hands.performed.count == 1 && app.commandAtWork == nil }
        hands.personGoes(to: TwoApps.list)
        try await say(in: app, then: TwoApps.inbox)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// The window goes along with the app, and one of the same app counts like another app.
    func testUndoThatIsNoKeyInAnotherWindowOfTheApp() async throws {
        var window = FrontWindow.Seen(number: 77, title: "Anna")
        frontWindow = { _ in window }
        let app = try opened(hearing: "")
        app.ask("type hello there")
        try await eventually("typed") { self.hands.performed.count == 1 && app.commandAtWork == nil }
        XCTAssertFalse(app.isUndoElsewhere(Sentence(text: "Undo that")))
        window = FrontWindow.Seen(number: 78, title: "Letter")
        XCTAssertTrue(app.isUndoElsewhere(Sentence(text: "Undo that")))
        await app.shutdown()
    }

    func testAKeyForATabThatIsNotShownAnyMoreIsLeft() async throws {
        var window = FrontWindow.Seen(number: 77, title: "(1) News")
        frontWindow = { _ in window }
        let app = try opened(hearing: "")
        app.ask("press command W")
        window = FrontWindow.Seen(number: 77, title: "Essay")
        hands.personTypes()
        try await eventually("they are told") { app.notice == InstantHands.otherTab }
        XCTAssertEqual(hands.performed, [])
        app.ask("press command W")
        window = FrontWindow.Seen(number: 77, title: "(2) Essay")
        hands.personTypes()
        try await eventually("it is done") { self.hands.performed.count == 1 && app.commandAtWork == nil }
        await app.shutdown()
    }

    func testHereIsNotAnotherWindowOrTab() async throws {
        for next in [FrontWindow.Seen(number: 78, title: "Letter"), FrontWindow.Seen(number: 77, title: "Letter")] {
            StubAPI.reset()
            answer("Friday works.")
            var window = FrontWindow.Seen(number: 77, title: "Anna")
            frontWindow = { _ in window }
            let app = try opened(hearing: "")
            try await ask(app, "Write a reply to Anna")
            app.ask("type your answer here")
            window = next
            try await eventually("they are told") { app.notice == InstantHands.withoutCursor }
            XCTAssertEqual(hands.performed, [])
            await app.shutdown()
        }
    }
}
