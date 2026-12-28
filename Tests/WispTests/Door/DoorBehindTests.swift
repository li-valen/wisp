import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// Steps of Claude Code in a window behind the one that the person has in front: they see who wants what, nothing of theirs is taken or handed out, and their
/// marks stay.
@MainActor
final class DoorBehindTests: DoorAppCase {
    private let hands = TwoApps()

    private func opened(sight: DoorSight = DoorSight()) throws -> AppState {
        picturedWindows = [77]
        let app = try openApp(hands, sight: sight, cues: NotedCues())
        app.drawings.frontApp = { [hands] in hands.pid }
        app.defaults.set(true, forKey: AppState.stopHintKey)
        return app
    }

    private func slip(_ app: AppState) -> String? { app.speaker.paper.slip?.text.lines.joined(separator: " ") }

    private func labels(_ answer: DoorAnswer) -> String { answer.text.components(separatedBy: "\n").filter { $0.hasPrefix("Screen ") }.joined(separator: "\n") }

    /// What they have in front by now is nobody's business.
    func testTheLookAfterStepsShowsTheirWindowAlone() async throws {
        let app = try opened()
        _ = await call(.look)
        hands.personGoes(to: TwoApps.list)
        let end = await call(.steps(["type e1 \"Milk\""]))
        XCTAssertFalse(end.hasFailed, end.text)
        XCTAssertEqual(hands.places, [100])
        XCTAssertEqual(end.pictures, 1)
        XCTAssertTrue(labels(end).contains(HandsPrompt.onlyWindow), end.text)
        XCTAssertTrue(end.text.contains("They are working in another window now, and yours is behind it."), end.text)
        picturedWindows = []
        let blind = await call(.steps(["type e1 \"Eggs\""]))
        XCTAssertEqual(blind.pictures, 0, "Rather none than one of the whole screen")
        XCTAssertTrue(blind.text.contains("go by the list"), blind.text)
        let pixel = await call(.steps(["click 140 130"]))
        XCTAssertTrue(pixel.text.contains("no picture of that screen now"), pixel.text)
        await app.shutdown()
    }

    func testTheSlipNamesTheAppThatTheStepsAreAbout() async throws {
        hands.slows = { _ in .milliseconds(400) }
        let app = try opened()
        _ = await call(.look)
        hands.personGoes(to: TwoApps.list)
        let running = begin(.steps(["type e1 \"Milk\""]))
        try await eventually("it acts") { app.isActing && self.slip(app) == "Claude Code: 1 step in Mail" }
        _ = await running.value
        await app.shutdown()
    }

    /// The numbers may mean something else by now, and nobody writes into the middle of their sentence.
    func testStepsAreNotDoneInAWindowThatThePersonHasUsedSince() async throws {
        let app = try opened()
        _ = await call(.look)
        hands.personTypes()
        let end = await call(.steps(["type e1 \"Milk\"", "key cmd+s"]))
        XCTAssertTrue(end.hasFailed)
        XCTAssertTrue(end.text.hasPrefix("Step 1 of 2 failed: the person has used that window since: look what is there now."), end.text)
        XCTAssertEqual(hands.performed, [])
        XCTAssertGreaterThan(end.pictures, 0, "It comes with a new look")
        let next = await call(.steps(["type e1 \"Milk\""]))
        XCTAssertFalse(next.hasFailed, next.text)
        await app.shutdown()
    }

    /// Their hands are wanted. That is seen also while the companion is hidden, and what stands in the panel stays.
    func testWhatItWaitsForStandsOnTheSlip() async throws {
        for isHidden in [false, true] {
            let app = try opened()
            app.notice = "I didn't send it, because you didn't answer."
            app.isHidden = isHidden
            hands.personGoes(to: TwoApps.inbox)
            _ = await call(.look)
            hands.personGoes(to: TwoApps.list)
            hands.needsHands(1_000)
            let writer = Task { [hands] in
                while !Task.isCancelled {
                    hands.personTypes()
                    try await Task.sleep(for: .milliseconds(200))
                }
            }
            let running = begin(.steps(["key cmd+n"]))
            try await eventually("it says so", within: 8) { self.slip(app) == "Claude Code needs your mouse and keyboard for a second." }
            hands.needsHands(0)
            writer.cancel()
            try await eventually("it goes on", within: 8) { self.slip(app) == "Claude Code: 1 step in Mail" || app.door.guest == nil }
            _ = await running.value
            XCTAssertEqual(app.notice, "I didn't send it, because you didn't answer.")
            XCTAssertEqual(heard.all, [])
            XCTAssertNil(slip(app))
            await app.shutdown()
        }
    }

    /// Both use the same watcher: whatever lets go of it last would leave the person without Esc.
    func testTheirOwnCommandWaitsUntilEverythingIsGivenBack() async throws {
        hands.slows = { _ in .milliseconds(500) }
        hands.givesBack(within: .milliseconds(400))
        let app = try opened()
        let running = begin(.steps(["key cmd+n"]))
        try await eventually("it acts") { self.hands.performed.count == 1 }
        app.ask("press command T")
        _ = await running.value
        try await eventually("theirs is under way") { self.hands.performed.count == 2 }
        XCTAssertNotNil(hands.watcher.onStop)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNotNil(hands.watcher.onStop, "Esc can still stop it")
        try await eventually("it is done") { self.hands.places.count == 1 && app.phase == .idle }
        await app.shutdown()
    }

    /// A board of the person's could lie right where the click goes.
    func testWindowsOfWispLetThroughWhatGoesToTheAppBehind() async throws {
        hands.slows = { _ in .milliseconds(300) }
        let app = try opened()
        let running = begin(.steps(["key cmd+n"]))
        try await eventually("it acts") { app.drawings.isLending }
        _ = await running.value
        XCTAssertFalse(app.drawings.isLending)
        await app.shutdown()
    }

    /// They ask for something in Notes and go on in Mail, where Claude Code's steps were done. Its look of that window is still due.
    func testTheLookThatIsLeftDoesNotTakeTheWindowFromTheirTask() async throws {
        for asksEarly in [true, false] {
            StubAPI.reset()
            answer("Sure.\n@do type \"Milk\"\n@do wait 0.8\n@do type \"Eggs\"\n@do done \"There.\"", "@do type \"Eggs\"\n@do done \"There.\"")
            hands.personGoes(to: TwoApps.inbox)
            let app = try opened(), before = hands.places.count
            _ = await call(.look)
            let early = await call(.steps(["wait 0.3", "key cmd+n"]), patience: 0)
            XCTAssertTrue(early.text.hasPrefix("Wisp is still working on it."), early.text)
            try await over(app)
            hands.personGoes(to: TwoApps.list)
            hands.readsSlowly(.milliseconds(asksEarly ? 1_500 : 500))
            // Before their question, so that it begins first, or while Claude thinks about it.
            let first = asksEarly ? begin(.status) : nil
            if asksEarly {
                try await eventually("it looks") { app.door.isLookingBehind }
                try await Task.sleep(for: .milliseconds(200))
                hands.readsSlowly(.milliseconds(50))  // and their own list is there long before that
            }
            app.ask("Write milk and eggs into my list")
            let second = asksEarly ? nil : begin(.status)
            try await eventually("the first is written", within: 8) { self.hands.places.count > before + 1 }
            XCTAssertFalse(app.door.isLookingBehind)
            hands.personGoes(to: TwoApps.inbox)
            try await finish(app)
            _ = await (first?.value, second?.value)
            let places = hands.places.dropFirst(before + 1)
            XCTAssertGreaterThanOrEqual(places.count, 2)
            XCTAssertTrue(places.allSatisfy { $0 == 200 }, "asked before it \(asksEarly): \(places)")
            hands.readsSlowly(.zero)
            // It is still there for whoever asks again.
            if !asksEarly {
                let late = await call(.status)
                XCTAssertGreaterThan(late.pictures, 0)
            }
            await app.shutdown()
            if FileManager.default.fileExists(atPath: address.folder.path) { try FileManager.default.removeItem(at: address.folder) }
        }
    }

    /// The look that is left would take the window away from what they have just asked for.
    func testNobodyLooksBehindWhileTheirCommandIsUnderWay() async throws {
        let app = try opened()
        let early = await call(.steps(["wait 0.3", "key cmd+n"]), patience: 0)
        XCTAssertTrue(early.text.hasPrefix("Wisp is still working on it."), early.text)
        try await over(app)
        hands.slows = { _ in .milliseconds(600) }
        app.ask("press command T")
        try await eventually("theirs is under way") { self.hands.performed.count == 2 }
        let status = await call(.status)
        XCTAssertTrue(status.text.hasPrefix("All 2 steps are done."), status.text)
        XCTAssertEqual(status.pictures, 0)
        try await eventually("it is done") { app.commandAtWork == nil }
        let later = await call(.status)
        XCTAssertGreaterThan(later.pictures, 0)
        await app.shutdown()
    }

    /// They cannot see the window that they are asked about.
    func testTheQuestionCanShowTheWindow() async throws {
        saysYes = true
        let app = try opened()
        _ = await call(.look)
        hands.personGoes(to: TwoApps.list)
        let end = await call(.steps(["click e1"]))
        XCTAssertFalse(end.hasFailed, end.text)
        XCTAssertEqual(questions, ["For Claude Code: “Send” in Mail (Inbox) sends this. Go ahead?"])
        XCTAssertEqual(hands.performed.first, "come forward")
        XCTAssertEqual(hands.places, [100])
        await app.shutdown()
    }

    /// Those of a checked proof stay for minutes, and nothing changes under them.
    func testTheirMarksStayWhileItWorksBehind() async throws {
        let clock = ManualClock()
        answer("You show it.\n@underline 100 100 200 \"gap\"\nZero is left out.", "Sure.\n@do type e1 \"Milk\"\n", "There.")
        let app = try opened()
        app.drawings.clock = clock
        _ = await call(.look)
        hands.personGoes(to: TwoApps.list)
        try await ask(app, "Check my proof")
        try await eventually("the marks wait") { clock.sleeping > 0 }
        clock.advance(by: .seconds(20))
        try await eventually("Escape is free again") { !app.drawings.marksTakeEscape }
        let end = await call(.steps(["type e1 \"Milk\""]))
        XCTAssertFalse(end.hasFailed, end.text)
        XCTAssertEqual(hands.places, [100])
        XCTAssertTrue(app.drawings.hasLastingMarks)
        XCTAssertEqual(app.drawings.screens.map(\.marks.count), [1, 0])
        app.drawings.isLending = true
        app.drawings.appActivated(100)
        app.drawings.isLending = false
        XCTAssertTrue(app.drawings.hasLastingMarks, "The front was only borrowed")
        app.drawings.appActivated(100)
        XCTAssertFalse(app.drawings.hasLastingMarks, "Now they have gone there")
        await app.shutdown()
    }
}
