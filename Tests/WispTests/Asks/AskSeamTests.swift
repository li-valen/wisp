import WispHandsCore
import WispHandsFakes
import XCTest
@testable import Wisp

/// From the person's words to the question, or to none.
@MainActor
final class AskSeamTests: HandsTestCase {
    /// Every item of a menu is there under its own title, text goes into a terminal, and every pixel lies on a question of macOS.
    private struct Listing: ElementListing {
        let hands: NotedHands

        func begin() {}
        func read() async throws -> ElementList { try await hands.read() }
        func aim(_ command: HandCommand, on screens: [ScreenFrame]) throws -> Aim {
            switch command {
            case let .menu(titles):
                let name = titles.last ?? ""
                return Aim(point: CGPoint(x: 20, y: 10), label: name, context: ActionContext(app: NotedHands.mail, kind: .item, name: name))
            case .click(.pixel, _): throw HandsFailure.permissionQuestion
            case .type: return Aim(context: ActionContext(app: AskSeamTests.terminal, kind: .area))
            default: return hands.aim(command, on: screens)
            }
        }
    }

    private nonisolated static let terminal = WispHandsCore.FrontApp(name: "Terminal", bundleID: "com.apple.Terminal")

    private func app(_ hands: NotedHands) throws -> AppState {
        try app(hands, tools: { HandsTools(listing: Listing(hands: hands), hands: hands, settling: hands, watcher: hands.watcher, poster: hands) })
    }

    private static let restart = "Sure.\n@do menu \"Apple > Restart…\"\n@do done \"It restarts.\""

    func testARestartThatWasAskedForJustHappens() async throws {
        let hands = NotedHands()
        let app = try app(hands)
        answer(Self.restart)
        try await ask(app, "Restart my Mac")
        XCTAssertEqual(questions, [])
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(app.lastReply, "Sure. It restarts.")
        await app.shutdown()
    }

    func testARestartThatNobodyWantedAsks() async throws {
        let hands = NotedHands()
        let app = try app(hands)
        answer(Self.restart)
        try await ask(app, "Make my Mac faster")
        XCTAssertEqual(questions, ["“Restart…” restarts your Mac, and you didn't ask for that. Go ahead?"])
        XCTAssertEqual(hands.performed, [])
        XCTAssertTrue(app.lastReply.hasSuffix("Okay, I left it and stopped there."), app.lastReply)
        await app.shutdown()
    }

    /// Claude has asked already, so the yes is for that.
    func testAYesToClaudesOwnQuestionIsEnough() async throws {
        let hands = NotedHands()
        let app = try app(hands)
        answer("It has been running for 40 days. Shall I restart your Mac now?", Self.restart, Self.restart)
        try await ask(app, "Why is my Mac so slow?")
        try await ask(app, "Yes, please")
        XCTAssertEqual(questions, [])
        XCTAssertEqual(hands.performed.count, 1)
        try await ask(app, "Thanks. What else can I do?")
        XCTAssertEqual(questions.count, 1, "that yes is over")
        await app.shutdown()
    }

    /// The command stands on a board of text and is never spoken. Whoever says "do it for me" has seen it.
    func testACommandOnABoardNeedsNoSecondQuestion() async throws {
        let hands = NotedHands()
        let app = try app(hands)
        hands.front = { Self.terminal }
        let step = "Sure.\n@do type \"sudo dscacheutil -flushcache\\n\"\n@do done \"It is empty.\""
        answer("@board text \"DNS cache\"\n@code \"sudo dscacheutil -flushcache\"\nPaste this line into Terminal and press Return. It asks for your password.\n", step)
        try await ask(app, "How do I clear my DNS cache?")
        XCTAssertEqual(app.drawings.boards.count, 1)
        try await ask(app, "Do it for me")
        XCTAssertEqual(questions, [])
        XCTAssertEqual(hands.performed.count, 1)
        await app.shutdown()
    }

    func testTheSameCommandAsksIfNobodySawIt() async throws {
        let hands = NotedHands()
        let app = try app(hands)
        hands.front = { Self.terminal }
        answer("Sure.\n@do type \"sudo dscacheutil -flushcache\\n\"\n@do done \"It is empty.\"")
        try await ask(app, "Clear my DNS cache")
        XCTAssertEqual(questions, ["“sudo dscacheutil -flushcache” in Terminal runs with administrator rights, and you didn't ask for that. Go ahead?"])
        await app.shutdown()
    }

    /// What they have asked for is done at once. If it was only Claude's idea, all that is open would go with it, so it is left alone.
    func testWithTheSwitchOffNothingAsks() async throws {
        for (words, count) in [("Restart my Mac", 1), ("Make my Mac faster", 0)] {
            let hands = NotedHands()
            let app = try app(hands)
            app.defaults.set(false, forKey: Switch.askBeforeRisky.rawValue)
            answer(Self.restart)
            try await ask(app, words)
            XCTAssertEqual(questions, [])
            XCTAssertEqual(hands.performed.count, count, words)
            await app.shutdown()
        }
    }

    // MARK: - What the question is about stays in view

    /// Claude has marked what it means. That goes once something changes on the screen, and not before the answer.
    func testMarksStayUntilTheYes() async throws {
        for isYes in [false, true] {
            let hands = NotedHands()
            let app = try app(hands)
            saysYes = isYes
            var marked: [Bool] = []
            onAsked = { marked += [app.drawings.screens.hasMarks] }
            StubAPI.reset()
            answer("@circle 100 100 80 40 \"This one\"\nThis is the button.\n@do click e1\n@do done \"Gone.\"")
            try await ask(app, "Send it")
            XCTAssertEqual(marked, [true])
            XCTAssertEqual(app.drawings.screens.hasMarks, !isYes)
            XCTAssertEqual(hands.performed.count, isYes ? 1 : 0)
            await app.shutdown()
        }
    }

    /// Nobody has paid when a page with plans has opened.
    func testWhatIsSaidAfterAYesThatOnlyMayCost() {
        for (name, words) in [("Upgrade", "Stopped. Part of it is done."), ("Start free trial", "Stopped. Part of it is done."), ("Buy now", "Stopped. It was already paid.")] {
            let log = TaskLog()
            var question = RiskQuestion(risk: .pay, app: "Safari", name: name)
            question.note.mayCost = name != "Buy now"
            log.asked(question)
            log.answered(question, isYes: true)
            log.note(.began(.click(.element(ElementID(1))), Aim(label: name)))
            log.note(.ended(hasWorked: true))
            XCTAssertEqual(log.wordsForStop, words, name)
        }
    }

    // MARK: - What macOS asks

    /// Claude hears why, and tells them.
    func testAPermissionIsLeftToThePerson() async throws {
        for asks in [true, false] {
            let hands = NotedHands()
            let app = try app(hands)
            app.defaults.set(asks, forKey: Switch.askBeforeRisky.rawValue)
            StubAPI.reset()
            answer("Sure.\n@do click 40 20\n@do done \"Allowed.\"", "macOS asks whether Zoom may use the camera. That is yours to answer.")
            let index = StubAPI.questions.count
            try await ask(app, "Join the meeting")
            XCTAssertEqual(hands.performed, [])
            XCTAssertEqual(questions, [])
            XCTAssertTrue(try sent(index + 1).prompt.contains("failed (only they answer what macOS asks: tell them what it wants to know)"))
            XCTAssertFalse(app.lastReply.contains("Allowed"), app.lastReply)
            await app.shutdown()
        }
    }

    func testWhatWispSaysAboutIt() {
        let log = TaskLog()
        log.failed(.permissionQuestion)
        XCTAssertEqual(log.words(forGivingUp: .failures), "That did not work: macOS asks something that only you can answer, so I stopped here.")
        let cases: [(MacChange, String)] = [
            (.restart, "I didn't restart your Mac, because you didn't answer."), (.shutDown, "I didn't shut your Mac down, because you didn't answer."),
            (.logOut, "I didn't log you out, because you didn't answer."), (.administrator, "I didn't run that command, because you didn't answer."),
            (.script, "I didn't run that script, because you didn't answer."), (.access, "I didn't change that, because you didn't answer."),
        ]
        for (change, words) in cases {
            var question = RiskQuestion(risk: nil, app: "Notes", name: "Restart…")
            question.note.change = change
            XCTAssertEqual(log.words(forNoAnswerTo: question), words)
        }
        var signing = RiskQuestion(risk: .submit, app: "Safari", name: "Sign")
        signing.note.isSigning = true
        XCTAssertEqual(log.words(forNoAnswerTo: signing), "I didn't sign it, because you didn't answer.")
    }

    func testTheSwitchNamesWhatElseItAsksAbout() throws {
        let tip = try XCTUnwrap(Switch.askBeforeRisky.tip(in: try settings()))
        for word in ["signature", "restart your Mac", "administrator", "you didn't ask for"] { XCTAssertTrue(tip.contains(word), word) }
        XCTAssertLessThan(tip.count, 330, "nobody reads more")
    }

    // MARK: - The window

    /// The ember has just flown to the button. Whoever is asked about it wants to see it.
    func testTheQuestionDoesNotCoverTheButton() {
        let area = CGRect(x: 0, y: 0, width: 1500, height: 900), size = CGSize(width: 320, height: 120)
        for pointer in [CGPoint(x: 20, y: 20), CGPoint(x: 750, y: 600), CGPoint(x: 700, y: 450)] {
            for x in stride(from: 0.0, through: 1500, by: 75) {
                for y in stride(from: 0.0, through: 900, by: 45) {
                    let button = CGPoint(x: x, y: y)
                    let frame = CGRect(origin: RiskWindow.origin(for: size, in: area, awayFrom: pointer, and: button), size: size)
                    XCTAssertFalse(frame.insetBy(dx: -20, dy: -20).contains(pointer), "\(pointer) \(button)")
                    XCTAssertFalse(frame.insetBy(dx: -40, dy: -40).contains(button), "\(pointer) \(button)")
                    XCTAssertTrue(area.contains(frame), "\(pointer) \(button)")
                }
            }
        }
    }

    /// On a small display it may lie over the button, and never under the pointer.
    func testThePointerMattersMoreThanTheButton() {
        let area = CGRect(x: 0, y: 0, width: 420, height: 300), size = CGSize(width: 320, height: 120)
        let pointer = CGPoint(x: 210, y: 220), button = CGPoint(x: 210, y: 60)
        let frame = CGRect(origin: RiskWindow.origin(for: size, in: area, awayFrom: pointer, and: button), size: size)
        XCTAssertFalse(frame.contains(pointer))
        XCTAssertTrue(area.contains(frame))
    }
}
