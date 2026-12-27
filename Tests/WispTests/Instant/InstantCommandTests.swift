import CoreGraphics
import WispCore
import WispHandsCore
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
        for sentence in ["scroll down", "zoom in", "a little more", "click", "press command t", "scroll up a page"] {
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

    // MARK: - Where it scrolls

    func testItScrollsWhatThePointerIsOn() async throws {
        let app = try app()
        try await say("scroll up a bit", to: app)
        XCTAssertEqual(window.performed.first?.pixel, PicturePixel(x: place.x, y: place.y - TwoDisplays.top, screen: 1))
        // Beside the window in front lies another one, with a page in it.
        window.app = .init(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries", frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        window.other = CGRect(x: 600, y: 0, width: 400, height: 2000)
        window.sights = [Self.bars(0.5)]
        try await say("scroll up a bit", to: app)
        XCTAssertNotNil(window.performed.last?.pixel, "The page is what they point at")
        // And here is nothing that scrolls.
        window.other = CGRect(x: 0, y: 0, width: 1, height: 1)
        try await say("scroll up a bit", to: app)
        XCTAssertNil(window.performed.last?.pixel, "so it is about the window in front")
        await app.shutdown()
    }

    func testAPageIsWhatCanBeSeen() async throws {
        let app = try app()
        try await say("page down", to: app)
        window.sights = [Self.bars(0.1, height: 600), Self.bars(0.2, height: 600)]
        try await say("two pages up", to: app)
        try await say("go to the top", to: app)
        XCTAssertEqual(window.performed.map(\.withoutPlace), [.scroll(.down, steps: 9), .scroll(.up, steps: 10), .scroll(.up, steps: 2_500)])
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

    /// In a chat, Claude would have to say what something without a name does. Whoever points at it knows.
    func testAThingWithoutANameIsClickedAllTheSame() async throws {
        let app = try app()
        window.app = .init(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", window: "general", frame: CGRect(x: 0, y: 0, width: 1512, height: 1000))
        try await say("click", to: app)
        XCTAssertEqual(window.performed.count, 1)
        XCTAssertNil(app.notice)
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

    // MARK: - Nothing moves

    func testTheEndOfAPageIsShownAndNotSaid() async throws {
        let app = try app()
        for (sentence, position, words) in [("scroll down", 1.0, "That's the end."), ("scroll up", 0, "That's the top."), ("scroll down", 0.4, "That didn't scroll.")] {
            window.sights = [Self.bars(position)]
            try await say(sentence, to: app)
            try await eventually(words) { app.notice == words }
        }
        XCTAssertEqual(heard.all, [])
        // This one moved, and that one says nothing about scrolling.
        for sights in [[Self.bars(0.4), Self.bars(0.5)], [], [Self.bars(0.4, isInPage: true)]] {
            window.sights = sights
            try await say("scroll down", to: app)
            try await Task.sleep(for: .milliseconds(450))
            XCTAssertNil(app.notice)
        }
        await app.shutdown()
    }

    // MARK: - Stopping

    func testStopIsAllThereIsToIt() async throws {
        let app = try app()
        for sentence in ["Stop", "never mind", "cancel that"] {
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

private extension TwoDisplays {
    /// The upper edge of the laptop's display, as the hands know it: its own height and that of the real main display differ in a test.
    @MainActor static var top: CGFloat { QuartzSpace.flipped(laptop.frame, mainHeight: TaskCamera.mainHeight).minY }
}
