import AppKit
import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// A guest at the door in the middle of what the person does: an answer that waits, a short command that takes a while, the settings, a hidden companion, and
/// a task that one of the two stops.
@MainActor
final class DoorBesideTests: DoorTogetherCase {
    private let hands = NotedHands()
    private static let busy = "Wisp is busy with something else. Try again in a moment."

    // MARK: - Who comes first

    func testAnAnswerThatWaitsIsLeftAlone() async throws {
        let app = try await open(hands)
        (StubAPI.answer, StubAPI.pace) = (["@circle 100 100 80 40 \"Share\"\nFirst this. "] + Array(repeating: "Then that. ", count: 14), 0.2)
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.contains("First this.") && app.phase == .speaking }
        let early = await call(.ask("What is on the screen?"))
        XCTAssertEqual(early.text, Self.busy)
        app.beginListening()
        try await eventually("it waits") { app.paused != nil }
        let talking = await call(.steps(["key cmd+n"]))
        XCTAssertTrue(talking.text.hasPrefix("The person is talking to Wisp right now."), talking.text)
        XCTAssertNotNil(app.paused)
        app.abandonListening()
        try await finish(app)
        XCTAssertTrue(app.lastReply.hasSuffix("Then that."), "All of it came")
        XCTAssertEqual(marks(app), ["Share"])
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    /// Nothing on the screen says that an app is starting, or that Wisp waits for a yes before it presses Return.
    func testAShortCommandOfThePersonsIsNotCutOff() async throws {
        hands.slows = { _ in .milliseconds(900) }
        let app = try await open(hands)
        for words in ["open github.com", "type hello there"] {
            let before = hands.performed.count
            app.ask(words)
            try await eventually("it began") { self.hands.performed.count == before + 1 }
            XCTAssertEqual(app.phase, .idle)
            for wish in [DoorWish.ask("What is on the screen?"), .steps(["key cmd+n"])] {
                let no = await call(wish)
                XCTAssertEqual(no.text, Self.busy, words)
            }
            try await eventually("it is over") { app.commandAtWork == nil }
            XCTAssertEqual(hands.performed.count, before + 1)
        }
        XCTAssertEqual(app.ownDeed, .inFront)
        let free = await call(.steps(["key cmd+n"]))
        XCTAssertFalse(free.hasFailed, free.text)
        await app.shutdown()
    }

    /// The person speaks while a guest is answered: that answer is over, and nothing of it waits.
    func testAGuestsAnswerNeverWaits() async throws {
        let app = try await open(hands, hearing: "Scroll down")
        (StubAPI.answer, StubAPI.pace) = (["First this. "] + Array(repeating: "Then that. ", count: 100), 0.2)
        let running = begin(.ask("How does it work?"))
        try await eventually("it arrives") { app.door.current?.said.isEmpty == false }
        app.beginListening()
        try await eventually("it is over") { app.door.guest == nil }
        XCTAssertNil(app.paused)
        let end = await running.value
        XCTAssertTrue(end.text.hasPrefix("The person stopped it."), end.text)
        try await Task.sleep(for: .milliseconds(300))
        app.finishListening()
        try await eventually("it was done for them") { self.hands.performed.count == 1 }
        app.cancel()
        await app.shutdown()
    }

    /// The keys can go up a moment before what a guest has asked for is stopped by that. The person's question counts from there all the same.
    func testLettingGoOfTheKeysCountsForThePerson() async throws {
        let app = try await open(hands)
        (StubAPI.answer, StubAPI.pace) = (["First this. "] + Array(repeating: "Then that. ", count: 100), 0.2)
        let running = begin(.ask("How does it work?"))
        try await eventually("it arrives") { app.door.current?.said.isEmpty == false }
        let earlier = ContinuousClock.now
        app.mark(.released)
        let released = ContinuousClock.now
        try await Task.sleep(for: .milliseconds(50))
        app.cancel()
        app.ownRecord.begin(isSpoken: true)
        let start = try XCTUnwrap(app.ownRecord.times?.start)
        XCTAssertTrue(earlier <= start && start <= released)
        _ = await running.value
        await app.shutdown()
    }

    // MARK: - The panel

    /// The answer to a question of theirs stands where the settings are. One for a guest stands nowhere.
    func testTheSettingsStayOpenForAGuest() async throws {
        let app = try await open(hands)
        (app.isPanelOpen, app.isShowingMore) = (true, true)
        app.rows.unfolded = [.door]
        answer("Owls.", "Owls.")
        try await guest(app, "What is on the screen?")
        _ = await call(.steps(["scroll down 3"]))
        XCTAssertTrue(app.isShowingMore)
        XCTAssertEqual(app.rows.unfolded, [.door])
        XCTAssertEqual(app.lastReply, "")
        try await ask(app, "What is on the screen?")
        XCTAssertFalse(app.isShowingMore)
        app.isPanelOpen = false
        await app.shutdown()
    }

    // MARK: - Hidden

    /// What Wisp only shows is said while it is hidden, but nobody at the Mac has asked for this.
    func testNothingIsSaidForAGuestWhileTheCompanionIsHidden() async throws {
        let app = try await open(hands)
        app.isHidden = true
        app.instant.knob = SoundKnob(level: { SoundLevel(volume: 0.5, isMuted: false) }, turn: { _ in true })
        let quiet = try await guest(app, "volume 40")
        XCTAssertEqual(quiet.text, "Volume 40%")
        answer("Sure.\n" + Self.answerToSend)
        try await guest(app, "Send it")
        XCTAssertEqual(questions, ["For Claude Code: “Send” in Mail (Inbox) sends this. Go ahead?"])
        (StubAPI.answer, StubAPI.stop) = (["It is a page about owls. And"], nil)  // the connection is lost in the middle
        let lost = await call(.ask("What is this?"))
        XCTAssertTrue(lost.hasFailed)
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    /// Somebody uses the Mac, and whoever has hidden the companion has to see that, too.
    func testTheSlipIsThereAlthoughTheCompanionIsHidden() async throws {
        let app = try await open(hands), model = Box()
        let overlay = Overlay(state: app, screens: { TwoDisplays.all.map(\.frame) }) { frame, made in
            model.last = made
            return NoStage(frame)
        }
        app.overlay = overlay
        overlay.show()
        app.isHidden = true
        hands.slows = { _ in .milliseconds(800) }
        let running = begin(.steps(["key cmd+n"]))
        try await eventually("it says who") { model.last?.written?.slip.text.lines == ["Claude Code: 1 step"] }
        XCTAssertTrue(model.last?.isAway ?? false)
        _ = await running.value
        try await eventually("it has gone") { model.last?.written == nil }
        app.speaker.paper.show(heard: "Where is Save?")
        try await eventually("it would be there by now") { app.speaker.paper.slip != nil }
        XCTAssertNil(model.last?.written, "Their own words are not shown")
        app.isHidden = false
        app.speaker.paper.stop()
        withExtendedLifetime(overlay) {}
        await app.shutdown()
    }

    /// Others may see the screen, and it is the same with the person's own words.
    func testAPasswordIsNotOnTheSlip() async throws {
        let app = try await open(hands)
        (StubAPI.answer, StubAPI.pace) = (["I can't. ", "Type it yourself."], 0.5)
        let running = begin(.ask("Log in, my password is hunter2"))
        try await eventually("it says who") { app.speaker.paper.slip != nil }
        XCTAssertEqual(app.speaker.paper.slip?.text.lines, ["Claude Code uses Wisp"])
        _ = await running.value
        try await eventually("the guest has gone") { app.door.guest == nil }
        try await guest(app, "type my password is hunter2")
        XCTAssertFalse(app.prompt(for: "What was that?", board: nil).contains("hunter2"), "Nobody has to hear of it a second time")
        await app.shutdown()
    }

    // MARK: - Stopped

    /// "It was already sent." is about a task of the person's, and not about the one that they have just stopped.
    func testWhyATaskStoppedIsAboutTheRightOne() async throws {
        saysYes = true
        let app = try await open(hands)
        let task = "Sure.\n@do key cmd+n\n@do done \"There.\""
        answer(Self.answerToSend, task, task, task)
        try await ask(app, "Send it")
        hands.slows = { if case .key = $0 { .seconds(20) } else { .zero } }
        for isHidden in [false, true] {
            app.isHidden = isHidden
            let said = heard.all.count, running = begin(.ask("Make a message"))
            try await eventually("it acts") { app.isActing && self.hands.performed.last == Self.pressed("cmd+n") }
            app.ask("scroll down")
            _ = await running.value
            try await eventually("that was done") { app.commandAtWork == nil }
            XCTAssertEqual(app.notice, "Stopped.")
            XCTAssertEqual(Array(heard.all.dropFirst(said)), isHidden ? ["Stopped."] : [], "They have stopped it, so they hear it")
        }
        let acts = hands.performed.count, running = begin(.ask("Make a message"))
        try await eventually("it acts") { app.isActing && self.hands.performed.count > acts }
        hands.watcher.onStop?(.escape)
        _ = await running.value
        XCTAssertEqual(app.notice, "Stopped.")
        await app.shutdown()
    }

    // MARK: - What asks

    /// Whoever asks for a restart gets one without a question. But a guest is a program, and the person may know nothing of it.
    func testWhatChangesTheMacAsksForAGuest() async throws {
        let mac = RestartDialog()
        let app = try await open(mac)
        for wish in [DoorWish.ask("Restart my Mac"), .steps(["click e1"])] {
            answer("Sure.\n@do click e1\n@do done \"Okay.\"")
            _ = await call(.look)
            let no = await call(wish)
            XCTAssertTrue(no.hasFailed && no.text.contains("That is final: don't try another way, ask them."), no.text)
            XCTAssertEqual(questions, ["For Claude Code: “Restart” restarts your Mac. Go ahead?"], "\(wish)")
            questions = []
            try await eventually("the guest has gone") { app.door.guest == nil }
        }
        XCTAssertEqual(mac.performed, [])
        answer("Sure.\n@do click e1\n@do done \"Okay.\"")
        try await ask(app, "Restart my Mac")
        XCTAssertEqual(questions, [], "They have asked for it themselves")
        XCTAssertEqual(mac.performed.count, 1)
        await app.shutdown()
    }

    /// Without Claude, too. Nobody but the person gets to see what stands on the line: they may have typed it.
    func testACommandInATerminalAsksForAGuestAndIsNotHandedOut() async throws {
        let line = "sudo dscacheutil -flushcache", shell = Shell(Self.terminal)
        let app = try await open(shell)
        var status = ""
        onAsked = { status = app.door.current.map { DoorWords.goingOn($0).parts.map { "\($0)" }.joined() } ?? "" }
        let end = await call(.steps(["type \"\(line)\\n\""]))
        XCTAssertTrue(end.hasFailed)
        XCTAssertEqual(questions, ["For Claude Code: “\(line)” in Terminal runs with administrator rights. Go ahead?"])
        XCTAssertTrue(status.contains("It waits for their answer to a question on the screen: For Claude Code: "), status)
        XCTAssertFalse(status.contains("dscacheutil"), status)
        XCTAssertFalse(end.text.contains("dscacheutil"), end.text)
        await app.shutdown()
    }
}

/// macOS asks whether it shall restart, and every click lands on Yes.
private final class RestartDialog: NotedHands, @unchecked Sendable {
    override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
        let app = WispHandsCore.FrontApp(name: "loginwindow", bundleID: "com.apple.loginwindow")
        return Aim(point: CGPoint(x: 40, y: 20), label: "Restart", context: ActionContext(app: app, kind: .button, name: "Restart"))
    }
}

/// Text goes into a terminal here.
private final class Shell: NotedHands, @unchecked Sendable {
    private let app: WispHandsCore.FrontApp

    init(_ app: WispHandsCore.FrontApp) {
        self.app = app
        super.init()
        front = { app }
    }

    override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim(context: ActionContext(app: app, kind: .area)) }
}

@MainActor private final class Box { var last: CompanionModel? }

private final class NoStage: CompanionStage {
    let frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    func show() {}
    func close() {}
    func place(at center: CGPoint, opacity: Double) {}
}
