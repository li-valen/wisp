import CoreGraphics
import WispCore
@testable import WispHandsCore
import XCTest
@testable import Wisp

/// "Scroll down", "next tab", "click", "again": done at once, and Claude never hears of it.
@MainActor
final class InstantCommandTests: InstantTestCase {
    private let nextTab = HandCommand.key(KeyChord(parsing: "ctrl+tab")!)

    // MARK: - Typed and said

    /// The panel would get the keys, and it lies over the window.
    func testATypedCommandGoesToTheWindowAndNotToThePanel() async throws {
        let app = try app()
        var isBehind: [Bool] = [], closed = 0
        app.onAct = { [window] in closed += window.performed.isEmpty ? 1 : 10 }
        window.onPerform = { _ in DispatchQueue.main.async { MainActor.assumeIsolated { isBehind += [app.drawings.isActing] } } }
        window.commandTime = .milliseconds(20)
        app.typed.text = "Scroll down"
        app.ask(try XCTUnwrap(app.typed.take()))
        XCTAssertEqual(app.phase, .idle, "There is nothing to think about")
        try await eventually("it scrolled") { !window.performed.isEmpty && !app.drawings.isActing }
        XCTAssertEqual(window.performed, [.scroll(.down, steps: 5)], "where the window is, whatever the pointer is on")
        XCTAssertEqual(closed, 1, "before the first step")
        XCTAssertEqual(isBehind, [true], "Boards let the wheel through meanwhile")
        XCTAssertFalse(app.isActing, "It is no task")
        XCTAssertEqual(app.typed.text, "")
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    /// From the keys to the wheel, with everything between.
    func testASpokenCommandIsDoneWhereThePointerIs() async throws {
        let app = try app(hearing: "Scroll down")
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        let released = ContinuousClock.now
        app.finishListening()
        try await eventually("it scrolled") { !window.performed.isEmpty }
        XCTAssertEqual(window.performed.map(\.withoutPlace), [.scroll(.down, steps: 5)])
        let pixel = try XCTUnwrap(window.performed.first?.pixel)
        XCTAssertEqual(pixel, PicturePixel(x: place.x, y: place.y - TwoDisplays.top, screen: 1))
        let wait = released.duration(to: try XCTUnwrap(window.firstCommandAt))
        print("From letting go of the keys to the scroll: \(wait)")
        XCTAssertLessThan(wait, .milliseconds(600))
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    /// The time from the last word to the first event, without the recognizer.
    func testItIsDoneAtOnce() async throws {
        let app = try app()
        try await say("next tab", to: app)  // the first one makes the hands
        var times: [Duration] = []
        for sentence in ["scroll down", "zoom in", "a little more", "click", "press command t", "scroll up a page", "type see you at five"] {
            var performed: ContinuousClock.Instant?
            let count = window.performed.count
            window.onPerform = { _ in
                let now = ContinuousClock.now
                DispatchQueue.main.async { MainActor.assumeIsolated { performed = now } }
            }
            let start = ContinuousClock.now
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), .done)
            try await eventually(sentence) { window.performed.count > count && performed != nil }
            times += [start.duration(to: try XCTUnwrap(performed))]
        }
        print("From the last word to the command: \(times)")
        XCTAssertLessThan(try XCTUnwrap(times.max()), .milliseconds(30))
        await app.shutdown()
    }

    // MARK: - Again

    func testAgainAndALittleMore() async throws {
        let app = try app()
        for sentence in ["scroll down a lot", "a little more", "a little more", "again", "one more page", "zoom in", "again", "a bit more", "next tab", "another one"] {
            try await say(sentence, to: app)
        }
        let zoom = HandCommand.key(KeyChord(parsing: "cmd+=")!)
        XCTAssertEqual(window.performed.map(\.withoutPlace), [
            .scroll(.down, steps: 12), .scroll(.down, steps: 6), .scroll(.down, steps: 6), .scroll(.down, steps: 12), .scroll(.down, steps: 9),
            zoom, zoom, zoom, nextTab, nextTab,
        ])
        await app.shutdown()
    }

    /// Somebody has looked ahead and wants to be where they were.
    func testBackUpIsAsFarAsItWentDown() async throws {
        let app = try app()
        for sentence in ["scroll back up", "page down", "scroll back up", "scroll up again", "scroll down 20", "scroll back up", "to the bottom", "scroll back up"] {
            try await say(sentence, to: app)
        }
        XCTAssertEqual(window.performed.map(\.withoutPlace), [
            .scroll(.up, steps: 5), .scroll(.down, steps: 9), .scroll(.up, steps: 9), .scroll(.up, steps: 9), .scroll(.down, steps: 20), .scroll(.up, steps: 20),
            .scroll(.down, steps: 2_500), .scroll(.up, steps: 5),
        ], "and never all the way, unless they say so")
        await app.shutdown()
    }

    func testAgainOnlyMeansTheLastCommandForAWhile() async throws {
        let app = try app()
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "again")), "Nothing came before it")
        try await say("scroll down", to: app)
        app.instant.now = { .now + InstantHands.repeatTime + .seconds(1) }
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "again")))
        app.instant.now = { .now }
        // A question to Claude lies between.
        try await say("scroll down", to: app)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "What does this mean?")))
        for sentence in ["again", "more", "a little more"] { XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence)), sentence) }
        try await say("another page", to: app)
        XCTAssertEqual(window.performed.last?.withoutPlace, .scroll(.down, steps: 9), "This one says all by itself")
        await app.shutdown()
    }

    // MARK: - Keys

    func testABrowserHasShortcutsOfItsOwn() async throws {
        let app = try app()
        for sentence in ["Back", "Reload", "New tab", "Find"] { XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence)), "\(sentence) in Notes") }
        try await say("undo that", to: app)
        isBrowserInFront = true
        for sentence in ["Back", "Reload the page", "open a new tab", "Find"] { try await say(sentence, to: app) }
        XCTAssertEqual(window.performed, ["cmd+z", "cmd+[", "cmd+r", "cmd+t", "cmd+f"].map { .key(KeyChord(parsing: $0)!) })
        await app.shutdown()
    }

    /// Cmd+R is Reply in Mail, and Run in Xcode.
    func testAgainInAnotherAppPressesNoKeyOfTheBrowser() async throws {
        let app = try app()
        isBrowserInFront = true
        for sentence in ["Reload", "again"] { try await say(sentence, to: app) }
        XCTAssertEqual(window.performed.count, 2)
        isBrowserInFront = false
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "again", pointer: pointer)))
        XCTAssertEqual(window.performed.count, 2)
        await app.shutdown()
    }

    func testForwardIsAboutThePageRightAfterGoingBack() async throws {
        let app = try app()
        isBrowserInFront = true
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Forward")), "This may be about the mail in front")
        for sentence in ["Back", "Back", "Forward", "Forward"] { try await say(sentence, to: app) }
        XCTAssertEqual(window.performed, ["cmd+[", "cmd+[", "cmd+]", "cmd+]"].map { .key(KeyChord(parsing: $0)!) })
        app.instant.now = { .now + InstantHands.repeatTime + .seconds(1) }
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Forward")))
        app.instant.now = { .now }
        try await say("Back", to: app)
        isBrowserInFront = false
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Forward")))
        await app.shutdown()
    }

    func testWhatWentWrongIsSaidInAFewWords() async throws {
        let app = try app()
        window.failure = HandsFailure.passwordField
        app.ask("press a")
        try await eventually("it was said") { !heard.all.isEmpty && app.phase == .idle }
        XCTAssertEqual(heard.all.joined(separator: " "), "Passwords are yours to type.")
        XCTAssertEqual(app.notice, "Passwords are yours to type.")
        await app.shutdown()
    }

    /// As with every task: the panel then shows the permission.
    func testWithoutThePermissionItSaysWhatIsMissing() async throws {
        let window = window
        let app = try app(NotedHands(), tools: {
            HandsTools(listing: window, hands: window, settling: NotedHands(), watcher: ForbiddenWatcher(), poster: window)
        })
        app.ask("next tab")
        try await eventually("it failed") { if case .failed = app.phase { true } else { false } }
        XCTAssertTrue(app.permissions.isMissingForSteps || app.permissions.isWantedForSteps)
        XCTAssertEqual(window.performed, [])
        await app.shutdown()
    }

    // MARK: - Clicking

    func testAClickLandsWhereThePointerIs() async throws {
        let app = try app()
        for sentence in ["click", "double click", "right click here"] { try await say(sentence, to: app) }
        let pixel = PicturePixel(x: place.x, y: place.y - TwoDisplays.top, screen: 1)
        XCTAssertEqual(window.performed, [ClickKind.single, .double, .right].map { .click(.pixel(pixel), $0) })
        await app.shutdown()
    }

    func testAClickLandsWhereTheKeysWereLetGo() async throws {
        let app = try app(hearing: "Click")
        let released = place
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        pointer = CGPoint(x: 900, y: 300)
        try await eventually("it clicked") { !window.performed.isEmpty }
        XCTAssertEqual(window.performed.first?.pixel, PicturePixel(x: released.x, y: released.y - TwoDisplays.top, screen: 1))
        await app.shutdown()
    }

    /// In a chat, Claude would have to say what something without a name does. Whoever points at it knows.
    func testAThingWithoutANameIsClickedAllTheSame() async throws {
        let app = try app()
        window.app = .init(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", window: "general", frame: CGRect(x: 0, y: 0, width: 1512, height: 1000))
        try await say("click", to: app)
        XCTAssertEqual(window.performed.count, 1)
        XCTAssertNil(app.notice)
        await app.shutdown()
    }

    /// Such as play in a web player that has the focus. Whoever says which key to press knows what it does.
    func testKeysReachAThingWithoutAName() async throws {
        let app = try app()
        window.context = ActionContext(kind: .button, name: "")
        window.context.isUnnamed = true
        for sentence in ["press space", "press enter"] { try await say(sentence, to: app) }
        XCTAssertEqual(window.performed, [.key(KeyChord(.named(.space))), .key(KeyChord(.named(.enter)))])
        // In a terminal nobody can read the line, except for the person.
        window.context = ActionContext()
        window.app = .init(name: "Ghostty", bundleID: "com.mitchellh.ghostty", window: "zsh", frame: CGRect(x: 0, y: 0, width: 1512, height: 1000))
        try await say("press enter", to: app)
        XCTAssertEqual(window.performed.count, 3)
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    func testAKeyOnSendStillAsks() async throws {
        let app = try app()
        window.context = ActionContext(kind: .button, name: "Send")
        try await say("press space", to: app)
        XCTAssertEqual(questions, ["“Space” in Notes (Groceries) sends this. Go ahead?"])
        XCTAssertEqual(window.performed, [])
        await app.shutdown()
    }

    func testATypedClickHasNoPlace() async throws {
        let app = try app()
        app.ask("click")
        try await finish(app)
        XCTAssertEqual(heard.all, ["Point at it and say click."])
        XCTAssertEqual(window.performed, [])
        await app.shutdown()
    }

    func testAClickOnSendAsks() async throws {
        let app = try app()
        window.context = ActionContext(kind: .button, name: "Send")
        try await say("click", to: app)
        XCTAssertEqual(questions, ["“Send” in Notes (Groceries) sends this. Go ahead?"])
        XCTAssertEqual(window.performed, [])
        XCTAssertEqual(app.notice, "Okay, I left it.")
        XCTAssertEqual(heard.all, [])
        saysYes = true
        try await say("click", to: app)
        XCTAssertEqual(window.performed.count, 1)
        XCTAssertNil(app.notice)
        app.defaults.set(false, forKey: Switch.askBeforeRisky.rawValue)
        try await say("click", to: app)
        XCTAssertEqual(questions.count, 2)
        await app.shutdown()
    }

    /// Something was circled, so "this" is that, and only Claude can tell where to click.
    func testAClickOnWhatWasCircledIsForClaude() async throws {
        let app = try app()
        let own = try await say("click this", to: app, about: true)
        XCTAssertNil(own)
        XCTAssertEqual(window.performed, [])
        await app.shutdown()
    }

    // MARK: - Stopping

    func testStopIsAllThereIsToIt() async throws {
        let app = try app()
        for sentence in ["Stop", "never mind", "cancel that", "No, stop", "Stop talking", "Be quiet"] {
            app.phase = .thinking
            app.ask(sentence)
            XCTAssertEqual(app.phase, .idle, sentence)
            XCTAssertNil(app.notice)
        }
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "stop", hasStoppedTask: true)), .done)
        XCTAssertEqual(app.notice, "Stopped.", "Holding the keys had ended a task")
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(window.performed, [])
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    /// An order that was circled is not what Wisp does right now. The word alone still stops, because a hand can circle without meaning to.
    func testCancelThisIsAboutWhatWasCircled() async throws {
        let app = try app()
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Cancel this", isAboutScreen: true, pointer: pointer)))
        for sentence in ["Stop", "never mind"] { XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence, isAboutScreen: true, pointer: pointer)), .done) }
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Cancel this", pointer: pointer)), "Nothing is going on that it could stop")
        await app.shutdown()
    }

    func testEscapeInTheMiddle() async throws {
        let app = try app()
        window.commandTime = .seconds(10)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "scroll down by 50", pointer: pointer)), .done)
        try await eventually("it scrolls") { !window.performed.isEmpty }
        watcher.onStop?(.escape)
        try await eventually("it stopped") { app.notice == "Stopped." }
        XCTAssertFalse(app.drawings.isActing)
        XCTAssertNil(watcher.onStop)
        await app.shutdown()
    }

    func testTheNextQuestionStopsIt() async throws {
        let app = try app()
        answer("It is a list.")
        window.commandTime = .seconds(10)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "scroll down by 50", pointer: pointer)), .done)
        try await eventually("it scrolls") { !window.performed.isEmpty }
        try await ask(app, "What is this?")
        XCTAssertEqual(app.lastReply, "It is a list.")
        XCTAssertFalse(app.drawings.isActing)
        XCTAssertNil(app.notice)
        await app.shutdown()
    }
}

@MainActor
private final class ForbiddenWatcher: StopWatching {
    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) throws { throw AccessError.notAllowed }
    func stop() {}
}
