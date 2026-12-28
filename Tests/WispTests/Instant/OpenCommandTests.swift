import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Open Notes", "open YouTube", "open my Projects folder": without Claude, from the words to what the hands are told.
@MainActor
final class OpenCommandTests: EarlyTestCase {
    private func withApps(running: Bool = true) {
        mac.apps = [AppName(name: "Notes", isRunning: running), AppName(name: "Safari", isRunning: true)]
        mac.folders = [OpenNames.Folder(name: "Projects", path: "~/Projects")]
        mac.front = "Mail"
    }

    private func open(_ address: String) -> String { "\(HandCommand.open(address))" }

    func testATypedSentenceOpensItAtOnce() async throws {
        withApps()
        let app = try app()
        var closed = 0
        app.onAct = { closed += 1 }
        for sentence in ["open Notes", "Switch to Safari.", "open github.com/farzaa/Clicky", "Open YouTube", "open my Projects folder", "open downloads"] {
            let count = hands.performed.count
            app.ask(sentence)
            XCTAssertEqual(app.phase, .idle, "There is nothing to think about")
            try await eventually(sentence) { self.hands.performed.count > count && self.hands.watcher.onStop == nil }
        }
        XCTAssertEqual(hands.performed, ["Notes.app", "Safari.app", "https://github.com/farzaa/Clicky", "https://youtube.com", "~/Projects", "~/Downloads"].map(open))
        XCTAssertEqual(closed, 6, "The panel would lie over it")
        XCTAssertNil(app.notice)
        XCTAssertEqual([StubAPI.questions.count, mac.picturesTaken, heard.all.count], [0, 0, 0])
        XCTAssertEqual(mac.opened, [], "Nothing is opened early for a typed sentence")
        await app.shutdown()
    }

    /// As before: it is there before the keys are up. But now nobody asks Claude about it.
    func testARunningAppComesForwardWhileTheKeysAreDown() async throws {
        withApps()
        let app = try app("please open the Notes app")
        try await hold(app) {
            XCTAssertEqual(mac.opened, ["Notes"])
            XCTAssertEqual(hands.performed, [])
        }
        try await eventually("it was opened") { !self.hands.performed.isEmpty }
        XCTAssertEqual(mac.opened, ["Notes"])
        XCTAssertEqual(hands.performed, [open("Notes.app")], "It may have been hidden, or without a window")
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(app.headStart.record.sent, 0)
        await app.shutdown()
    }

    func testANameThatNobodyKnowsIsForClaude() async throws {
        withApps()
        let app = try app()
        answer("Here it is.")
        for sentence in ["Open the login flow", "open Notes and write a list", "open settings", "open it", "open my taxes folder"] {
            XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence)), sentence)
        }
        app.ask("open the login flow")
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    /// The shelf itself only takes it as "the login flow board". An app that is called the same comes first.
    func testABoardIsOpenedByItsTitle() async throws {
        withApps()
        let app = try app()
        answer("@board flow \"Login flow\"\n@node a \"Open the app\"\nThere.")
        app.ask("Draw it")
        try await finish(app)
        app.drawings.close(app.drawings.boards[0].id)
        for words in ["open the login", "open the login flow"] { XCTAssertEqual(app.earlyLeave(for: words), .none, words) }
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "open the login")))
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "launch the login flow")))
        app.ask("Open the login flow")
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Login flow"])
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual([hands.performed.count, StubAPI.questions.count], [0, 1])
        app.drawings.close(app.drawings.boards[0].id)
        mac.apps += [AppName(name: "Login Flow", isRunning: true)]
        app.ask("Open the login flow")
        try await eventually("the app was opened") { !self.hands.performed.isEmpty }
        XCTAssertEqual(hands.performed, [open("Login Flow.app")])
        XCTAssertEqual(app.drawings.boards.count, 0)
        await app.shutdown()
    }

    /// What may happen before the keys are up. An app that has to start is left to the hands, who start it behind what somebody may be typing in by then.
    func testWhatMayHappenEarly() async throws {
        withApps()
        mac.apps += [AppName(name: "Slack", isRunning: false)]
        let app = try app(), only = EarlyLeave(mayAsk: false, mayOpen: true)
        for (words, leave) in [
            ("open Notes", only), ("switch to Safari please", only), ("open Slack", .none), ("open", .none), ("open the", .none), ("open YouTube", .none), ("open Notes and write a list", .all),
            ("open the second link", .all), ("type hello", .none), ("volume", .none), ("copy your answer", .none),
        ] as [(String, EarlyLeave)] {
            XCTAssertEqual(app.earlyLeave(for: words), leave, words)
        }
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    /// They hear nothing, so it says where it is.
    func testWhatIsBehindSomethingIsSaidToBe() async throws {
        withApps()
        let app = try app(), notes = try XCTUnwrap(OpenWords.wish(in: "open Notes", isSpoken: true, among: app.instant.names))
        hands.front = { FrontApp(name: "Mail", bundleID: "com.apple.mail", pid: 5) }
        let news = await app.instant.news(of: notes, after: .opened(7), in: nil), inFront = await app.instant.news(of: notes, after: .opened(5), in: nil)
        let away = await app.instant.news(of: notes, after: .opened(7), in: .elsewhere), unknown = await app.instant.news(of: notes, after: nil, in: nil)
        XCTAssertEqual(news, .shows("Notes is behind your window."))
        XCTAssertEqual(away, .shows("Notes is on another desktop."))
        XCTAssertNil(inFront)
        XCTAssertNil(unknown)
        await app.shutdown()
    }

    func testWhatWentWrongIsSaid() async throws {
        withApps()
        let app = try app()
        for (failure, words) in [
            (HandsFailure.notAnswering, "That app isn't answering."), (.noSuchApp, "I can't find that app."), (.system("no such folder"), "I can't open that."), (.theirWindow, "You're typing in that window, so I didn't open it."),
        ] {
            hands.fails = { _ in failure }
            app.ask("open Notes")
            try await eventually(words) { app.notice == words && app.phase == .idle }
        }
        await app.shutdown()
    }

    /// Without the permission nobody could stop it.
    func testWithoutThePermissionItSaysWhatIsMissing() async throws {
        withApps()
        hands = LockedHands()
        let app = try app()
        app.ask("open Notes")
        try await eventually("it failed") { if case .failed = app.phase { true } else { false } }
        guard case let .failed(reason) = app.phase else { return XCTFail("\(app.phase)") }
        XCTAssertTrue(reason.contains("Accessibility"), reason)
        await app.shutdown()
    }

    /// This is asked for every word that is heard, and between the last word and the question.
    func testItTakesNoTime() async throws {
        mac.apps = (0 ..< 200).map { AppName(name: "Some App \($0)", isRunning: $0 < 20) }
        mac.folders = (0 ..< 100).map { OpenNames.Folder(name: "Folder \($0)", path: "~/Folder \($0)") }
        let app = try app()
        func time(_ sentences: [String]) -> Duration {
            ContinuousClock().measure { for sentence in sentences { _ = (app.instant.mayTake(sentence), app.instant.command(in: sentence)) } } / sentences.count
        }
        _ = time(["What is this", "open it"])
        let ordinary = ["What does this button do", "Why is the kernel a subspace of the domain of T", "How do I export this as a PDF?", "Can you explain the second line again, but slower?"]
        let questions = time(ordinary)
        let openings = time(["open the second link", "open Some App 7", "open the folder 80 folder", "go to the settings"])
        let before = ContinuousClock().measure { for sentence in ordinary { _ = (InstantWords.mayBecomeWish(sentence), InstantWords.wish(in: sentence)) } } / ordinary.count
        print("A question: \(questions), of which \(before) for keys, clicks and the wheel. Something that begins with opening: \(openings)")
        XCTAssertLessThan(questions, .milliseconds(1))
        XCTAssertLessThan(openings, .milliseconds(10))
        await app.shutdown()
    }
}

/// Hands on a Mac where Wisp may not listen for Escape.
private final class LockedHands: NotedHands, @unchecked Sendable {
    init() { super.init() }
    override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim() }
    @MainActor override var tools: HandsTools { HandsTools(listing: self, hands: self, settling: self, watcher: Locked(), poster: self) }

    private final class Locked: StopWatching {
        func start(_ onStop: @escaping @MainActor (StopReason) -> Void) throws { throw AccessError.notAllowed }
        func stop() {}
    }
}

/// The folders at home, on a folder that is made for it.
final class HomeFoldersTests: XCTestCase {
    func testOnlyFoldersThatCanBeSeenCount() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "wisp-home-\(UUID().uuidString)")
        defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: home)) }
        for name in ["Projects", ".hidden", "Some App.app", "math 12"] { try FileManager.default.createDirectory(at: home.appending(path: name), withIntermediateDirectories: true) }
        try Data().write(to: home.appending(path: "notes.txt"))
        XCTAssertEqual(HomeFolders.folders(in: home.path).map(\.name).sorted(), ["Projects", "math 12"])
        XCTAssertEqual(HomeFolders.folders(in: home.path).first { $0.name == "Projects" }?.path, home.path + "/Projects")
        XCTAssertEqual(HomeFolders.folders(in: home.path + "/missing"), [])
    }
}
