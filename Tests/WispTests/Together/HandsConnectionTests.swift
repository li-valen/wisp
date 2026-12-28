import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// Connections between a task, the app and the door that nothing else would notice if they got lost.
@MainActor
final class HandsConnectionTests: DoorAppCase {
    private let hands = TwoApps()

    private func opened() throws -> AppState {
        let app = try openApp(hands, cues: NotedCues())
        app.drawings.frontApp = { [hands] in hands.pid }
        app.defaults.set(true, forKey: AppState.stopHintKey)
        return app
    }

    /// `HandsLink.waits(for:)`: nobody would know why nothing happens.
    func testATaskThatWaitsForTheirHandsSaysSo() async throws {
        answer("Sure.\n@do key cmd+n\n@do done \"There.\"")
        hands.needsHands(1_000)
        let app = try opened()
        app.ask("Make a new note and tell me when it is there")
        try await eventually("Claude was asked") { StubAPI.questions.count == 1 }
        hands.personGoes(to: TwoApps.list)
        let writer = Task { [hands] in
            while !Task.isCancelled {
                hands.personTypes()
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        try await eventually("it says so", within: 10) { app.notice == "I need your mouse and keyboard for a second." }
        XCTAssertTrue(app.isWaitNoticeShown)
        hands.needsHands(0)
        writer.cancel()
        try await finish(app)
        XCTAssertEqual(app.notice, "There.")
        await app.shutdown()
    }

    /// `Hands.run`: both use the same watcher, and whatever lets go of it last would leave the person without Esc.
    func testTheirQuestionWaitsUntilAGuestsStepHasGivenEverythingBack() async throws {
        hands.slows = { _ in .milliseconds(500) }
        hands.givesBack(within: .milliseconds(600))
        answer("Sure.\n@do key cmd+t\n@do done \"There.\"")
        let app = try opened()
        let running = begin(.steps(["key cmd+n"]))
        try await eventually("it acts") { self.hands.performed.count == 1 }
        app.ask("Open a new tab here, please, and tell me when it is there")
        _ = await running.value
        try await eventually("theirs is under way") { self.hands.performed.count == 2 }
        XCTAssertNotNil(hands.watcher.onStop)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNotNil(hands.watcher.onStop, "Esc can still stop it")
        try await finish(app)
        XCTAssertEqual(hands.places.count, 1)
        await app.shutdown()
    }

    /// `DoorWords.news`: what a guest had typed goes with the person's next question to Claude, but no password.
    func testAPasswordOfAGuestsTaskIsNotTold() async throws {
        answer("Sure.\n@do type \"x\"\n@do done \"There.\"", "Hm.")
        let app = try opened()
        let secret = "My password is hunter2Hunter2!"
        XCTAssertTrue(Secrets.isOne(secret))
        _ = await call(.ask(secret + " Fill it in"))
        try await over(app)
        try await ask(app, "What did it do?")
        let prompt = try sent(StubAPI.questions.count - 1).prompt
        XCTAssertTrue(prompt.contains("Claude Code"), prompt)
        XCTAssertFalse(prompt.contains("hunter2"), prompt)
        await app.shutdown()
    }

    /// `AppState.systemForWhoeverAsks`: any program could ask for what the person wants Wisp to know about them.
    func testNoFactOfThePersonsGoesWithAGuest() async throws {
        let app = try opened()
        answer("Two owls.", "Hm.")
        _ = app.ownAnswer(to: Sentence(text: "Remember that I live in Lisbon"))
        try await eventually("it is remembered") { app.system.contains("Lisbon") && app.phase == .idle }
        let visitor = DoorVisitor(sender, host: DoorHost(of: nil, bundleID: nil))
        app.door.begin(DoorTask("What is there?", for: visitor, after: nil), for: visitor) {}
        XCTAssertFalse(app.systemForWhoeverAsks.contains("Lisbon"))
        app.door.leave()
        XCTAssertTrue(app.systemForWhoeverAsks.contains("Lisbon"))
        _ = await call(.ask("What is on the screen?"))
        try await over(app)
        try await ask(app, "And now?")
        XCTAssertEqual([try sent(0).system, try sent(1).system].map { $0.contains("Lisbon") }, [false, true])
        await app.shutdown()
    }
}
