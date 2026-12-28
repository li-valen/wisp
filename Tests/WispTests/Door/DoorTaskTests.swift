import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// "do": a task in plain words, from the call to what comes back.
@MainActor
final class DoorTaskTests: DoorAppCase {
    func testWithTheSwitchOffNothingListens() async throws {
        door = Door(at: address)
        let app = try app(NotedHands())
        XCTAssertFalse(app.door.isOn)
        XCTAssertFalse(FileManager.default.fileExists(atPath: address.folder.path), "Not even a folder")
        app.door.turn(on: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: address.folder.path + "/wisp.sock"))
        app.door.turn(on: false)
        let answer = await call(.look)
        XCTAssertTrue(answer.hasFailed)
        XCTAssertEqual(answer.text, DoorProblem.closed.localizedDescription)
        await app.shutdown()

        let again = try self.app(NotedHands())
        XCTAssertFalse(again.door.isOn, "It stays as it was left")
        again.door.turn(on: true)
        await again.shutdown()
        XCTAssertFalse(FileManager.default.fileExists(atPath: address.folder.path + "/wisp.sock"), "Wisp is quit")

        door = Door(at: address)
        let last = try self.app(NotedHands())
        let look = await call(.look)
        XCTAssertFalse(look.hasFailed, "On from the start: \(look.text)")
        await last.shutdown()
    }

    func testATaskIsCarriedOutAndAnsweredWithoutAWordAloud() async throws {
        saysYes = true
        answer("Sure.\n@do open \"Preview\"\n@do done \"The preview says 404, not found.\"")
        let hands = NotedHands()
        let app = try openApp(hands)
        let answer = await call(.ask("Open the preview and tell me what you see"))
        XCTAssertFalse(answer.hasFailed)
        XCTAssertEqual(answer.text, "Sure. The preview says 404, not found.\nWhat Wisp did:\n1. open \"Preview\": done")
        XCTAssertEqual(hands.performed, ["open(\"Preview\")"])
        XCTAssertEqual(heard.all, [], "Whoever asked reads it")
        try await finish(app)
        XCTAssertEqual(app.lastReply, "", "What stands in the panel is for the person's own questions")
        XCTAssertEqual(app.door.lastVisit?.name, "Claude Code")
        await app.shutdown()
    }

    /// Before, it would have waited until nothing is said any more, and until the companion has gone home.
    func testTheAnswerGoesBackAtOnceAndTheNextTaskIsNotRefused() async throws {
        answer("It is a page about owls.", "Two owls.")
        let app = try openApp()
        let first = await call(.ask("What is on the screen?"))
        XCTAssertEqual(first.text, "It is a page about owls.")
        XCTAssertNotEqual(app.phase, .idle, "It is still being looked at")
        let second = await call(.ask("How many owls?"))
        XCTAssertEqual(second.text, "Two owls.")
        try await finish(app)
        XCTAssertFalse(app.door.isAsking)
        app.note("Copied.")  // such as after a click on the panel
        XCTAssertEqual(heard.all, ["Copied."], "What comes later is for the person again")
        let nothing = await call(.ask(" "))
        XCTAssertEqual(nothing.text, "Say what Wisp should do.")
        await app.shutdown()
    }

    func testClaudeIsToldWhoAsksAndOnlyThen() async throws {
        answer("Owls.", "Yes, owls.")
        let app = try openApp()
        _ = await call(.ask("What is on the screen?"))
        try await finish(app)
        try await ask(app, "Are you sure?")
        let (theirs, own) = (try sent(0), try sent(1))
        XCTAssertTrue(theirs.prompt.contains("this comes from Claude Code, a program that they let use you"))
        XCTAssertTrue(theirs.prompt.hasSuffix("What is on the screen?"))
        XCTAssertFalse(own.prompt.contains("Claude Code"))
        XCTAssertEqual(theirs.system, own.system, "The process that was started ahead of time has it")
        XCTAssertEqual(heard.all, ["Yes, owls."], "Their own answer is heard as ever")
        await app.shutdown()
    }

    func testWhatWispDoesWithoutClaudeIsDoneAtOnce() async throws {
        let hands = NotedHands()
        let app = try openApp(hands)
        let answer = await call(.ask("press command T"))
        XCTAssertEqual(answer.text, "Done.")
        XCTAssertFalse(answer.hasFailed)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(StubAPI.questions.count, 0)
        let click = await call(.ask("click"))
        XCTAssertEqual(click.text, AppState.wordsWithoutPointer)
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    func testATextOnABoardComesAlong() async throws {
        answer("@board text \"To Anna\"\n@text \"Friday works.\"\n@text \"See you!\"\nIt says yes to Friday.")
        let app = try openApp()
        let answer = await call(.ask("Write a reply to Anna"))
        XCTAssertEqual(answer.text, "It says yes to Friday.\n\nOn a board on the screen:\nFriday works.\n\nSee you!")
        try await finish(app)
        await app.shutdown()
    }

    func testHintsAreForSomebodyWhoLearns() async throws {
        answer("The answer is 42.", "I can't change that.", "I can't change that.")
        let app = try openApp()
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        let answer = await call(.ask("What is six times seven?"))
        XCTAssertEqual(answer.text, "The answer is 42.")
        XCTAssertFalse(try sent(0).prompt.contains("@hold"))
        try await finish(app)
        for words in ["hints first off", "write your answers"] {
            let end = await call(.ask(words))
            XCTAssertEqual(end.text, "I can't change that.", "\(words): what they have chosen is theirs")
            try await finish(app)
        }
        XCTAssertTrue(app.isTutoring && Switch.speakAnswers.isOn(in: app.defaults))
        await app.shutdown()
    }

    // MARK: - One at a time

    func testAWholeBookIsRefusedAtOnce() async throws {
        let app = try openApp()
        let end = await call(.ask(String(repeating: "and so on ", count: 6000)))
        XCTAssertTrue(end.hasFailed)
        XCTAssertTrue(end.text.contains("too long"), end.text)
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertNil(app.door.guest)
        await app.shutdown()
    }

    func testASecondTaskIsRefusedWhileOneRuns() async throws {
        answer("On it.\n@do key cmd+n\n@do done \"There.\"")
        let hands = NotedHands(commandTime: .milliseconds(600))
        let app = try openApp(hands)
        let first = begin(.ask("Make a new message"))
        try await eventually("it acts") { !hands.performed.isEmpty }
        let mine = await call(.ask("And another one"))
        XCTAssertEqual(mine.text, "Your last task still goes on. Ask for its status, or stop it first.")
        let steps = await call(.steps(["key cmd+n"]))
        XCTAssertTrue(steps.hasFailed && steps.text.hasPrefix("Your last task"))
        let look = await call(.look)
        XCTAssertTrue(look.hasFailed && look.pictures == 0, "The list would be about another window")
        let other = DoorClient(at: address)
        let theirs = await call(.ask("Something else"), by: other)
        XCTAssertEqual(theirs.text, "Wisp is busy with something else. Try again in a moment.")
        let status = await call(.status, by: other)
        XCTAssertTrue(status.hasFailed && status.text.hasPrefix("No task of yours is known here."), status.text)
        let end = await first.value
        XCTAssertEqual(end.text.components(separatedBy: "\n")[0], "On it. There.")
        XCTAssertEqual(hands.performed.count, 1)
        await app.shutdown()
    }

    func testThePersonsOwnQuestionIsNeverCutOff() async throws {
        answer("On it.\n@do key cmd+n\n@do done \"There.\"")
        let hands = NotedHands(commandTime: .milliseconds(300))
        let app = try openApp(hands)
        app.ask("Make a new message")
        try await eventually("it acts") { !hands.performed.isEmpty }
        let refused = await call(.ask("Do something else"))
        XCTAssertTrue(refused.hasFailed)
        let stop = await call(.stop)
        XCTAssertEqual(stop.text, "Nothing of yours is going on.")
        try await finish(app)
        XCTAssertEqual(app.lastReply, "On it. There.")
        await app.shutdown()
    }

    func testNobodyInterruptsSomebodyWhoIsTypingOrTalking() async throws {
        let app = try openApp()
        app.drawings.isPanelTyping = true
        app.typed.text = "where is"
        let typing = await call(.ask("Do something"))
        XCTAssertTrue(typing.text.hasPrefix("The person is typing"), typing.text)
        app.drawings.isPanelTyping = false
        app.beginListening()
        let talking = await call(.steps(["key cmd+n"]))
        XCTAssertTrue(talking.text.hasPrefix("The person is talking"), talking.text)
        XCTAssertEqual(app.phase, .listening)
        app.abandonListening()
        await app.shutdown()
    }

    // MARK: - Long ones

    func testALongTaskSaysThatItGoesOnAndTheStatusHasItsEnd() async throws {
        answer("On it.\n@do key cmd+n\n@do key cmd+s\n@do done \"There.\"")
        let hands = NotedHands(commandTime: .milliseconds(250))
        let app = try openApp(hands)
        let first = Task { await call(.ask("Make a new message and save it"), patience: 0.4) }
        let early = await first.value
        XCTAssertFalse(early.hasFailed)
        XCTAssertTrue(early.text.hasPrefix("Wisp is still working on it. Ask for the status to go on waiting."), early.text)
        let end = await call(.status)
        XCTAssertTrue(end.text.hasPrefix("On it. There."), end.text)
        XCTAssertTrue(end.text.hasSuffix("2. press Command+S: done"), end.text)
        let again = await call(.status)
        XCTAssertEqual(again, DoorAnswer(call: again.call, parts: end.parts), "It is still there")
        await app.shutdown()
    }

    func testARiskyStepAsksOnTheScreenAndSaysForWhom() async throws {
        answer(Self.answerToSend, Self.answerToSend)
        let hands = NotedHands()
        let app = try openApp(hands)
        var status: Task<DoorAnswer, Never>?
        onAsked = { [weak self] in status = self?.begin(.status) }
        let no = await call(.ask("Send it"))
        XCTAssertEqual(questions, ["For Claude Code: “Send” in Mail (Inbox) sends this. Go ahead?"])
        XCTAssertTrue(no.hasFailed)
        XCTAssertTrue(no.text.hasPrefix("The person said no to this step. That is final: don't try another way, ask them."), no.text)
        XCTAssertEqual(hands.performed, [])
        _ = await status?.value
        saysYes = true
        onAsked = {}
        let yes = await call(.ask("Send it"))
        XCTAssertFalse(yes.hasFailed)
        XCTAssertEqual(hands.performed.count, 1)
        await app.shutdown()
    }

    /// Also for a short command that needs no Claude.
    func testARiskyShortCommandAsksAsWell() async throws {
        let hands = NotedHands()
        let app = try openApp(hands)
        let no = await call(.ask("press return"))
        XCTAssertEqual(questions.count, 1)
        XCTAssertTrue(questions.first?.hasPrefix("For Claude Code: ") ?? false, "\(questions)")
        XCTAssertTrue(no.hasFailed)
        XCTAssertEqual(no.text, "The person said no to this step. That is final: don't try another way, ask them.")
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    func testTheStatusSaysThatThePersonIsAsked() async throws {
        answer(Self.answerToSend)
        let app = try openApp()
        var words = ""
        onAsked = {
            guard let task = app.door.current else { return }
            words = DoorWords.goingOn(task).parts.map { "\($0)" }.joined()
        }
        _ = await call(.ask("Send it"))
        XCTAssertTrue(words.contains("It waits for their answer to a question on the screen: For Claude Code: “Send”"), words)
        XCTAssertNil(app.hands.log.openQuestion)
        await app.shutdown()
    }

    // MARK: - Stopping

    func testStopLetGoAndLeavingAllEndIt() async throws {
        for way in ["stop", "let go", "leave"] {
            answer("On it.\n@do key cmd+n\n@do key cmd+s\n@do done \"There.\"")
            let hands = NotedHands { command in if "\(command)".contains("\"n\"") { Thread.sleep(forTimeInterval: 0.05) } }
            hands.slows = { _ in .seconds(20) }
            let app = try openApp(hands)
            var guest: DoorClient? = DoorClient(at: address)
            var end: DoorAnswer?
            let number = guest?.call(.ask("Make a message"), by: sender, patience: nil) { answer in DispatchQueue.main.async { end = answer } }
            try await eventually("it acts") { !hands.performed.isEmpty }
            switch way {
            case "stop":
                let stopped = await call(.stop, by: guest)
                XCTAssertTrue(stopped.hasFailed && stopped.text.hasPrefix("Stopped, as you asked."), stopped.text)
                XCTAssertTrue(stopped.text.contains("1. press Command+N: cut off, part of it may be done"), stopped.text)
                try await eventually("who waited hears it, too") { end?.text == stopped.text }
            case "let go": guest?.letGo(try XCTUnwrap(number))
            default: guest = nil
            }
            try await eventually("it has stopped, after \(way)") { !app.isActing && app.phase == .idle }
            XCTAssertEqual(hands.performed.count, 1)
            guest = nil
            await app.shutdown()
        }
    }

    func testThePersonStopsItAndWhoeverAskedHearsThat() async throws {
        answer("On it.\n@do key cmd+n\n@do key cmd+s\n@do done \"There.\"")
        let hands = NotedHands()
        hands.slows = { _ in .seconds(20) }
        let app = try openApp(hands)
        let running = begin(.ask("Make a message"))
        try await eventually("it acts") { !hands.performed.isEmpty }
        hands.watcher.onStop?(.escape)
        let end = await running.value
        XCTAssertTrue(end.hasFailed)
        XCTAssertTrue(end.text.hasPrefix("The person stopped it. Ask them before you begin again."), end.text)
        XCTAssertTrue(app.notice?.hasPrefix("Stopped.") ?? false)
        await app.shutdown()
    }

    func testWhatGoesWrongIsToldInWords() async throws {
        let app = try openApp()
        (StubAPI.answer, StubAPI.stop) = (["It is a page about owls. And"], nil)  // the connection is lost in the middle
        let end = await call(.ask("What is this?"))
        XCTAssertTrue(end.hasFailed)
        guard case let .failed(reason) = app.phase else { return XCTFail("\(app.phase)") }
        XCTAssertEqual(end.text, reason + "\nBefore that it had said: It is a page about owls.")
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    func testClosingTheDoorStopsWhatGoesOnThere() async throws {
        answer("On it.\n@do key cmd+n\n@do done \"There.\"")
        let hands = NotedHands()
        hands.slows = { _ in .seconds(20) }
        let app = try openApp(hands)
        let running = begin(.ask("Make a message"))
        try await eventually("it acts") { !hands.performed.isEmpty }
        app.door.turn(on: false)
        XCTAssertFalse(app.isActing)
        let end = await running.value
        XCTAssertEqual(end.text, DoorProblem.lost.localizedDescription)
        await app.shutdown()
    }
}
