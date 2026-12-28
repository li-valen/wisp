import AppKit
import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// How something for somebody at the door ends: who may end it, what they hear, and what is kept.
@MainActor
final class DoorEndTests: DoorAppCase {
    private let session = NSWorkspace.shared.notificationCenter
    private let keys = FakeKeyboard()

    // MARK: - A locked Mac

    private func lockable(_ hands: NotedHands = NotedHands()) throws -> AppState {
        keyboard = keys.keyboard
        let app = try openApp(hands, cues: NotedCues())
        app.shortcuts.gate.open()
        return app
    }

    private func pictures(_ app: AppState) -> Int {
        guard let task = app.door.current else { return -1 }
        return ((task.report?.parts ?? []) + task.look).count { if case .jpeg = $0 { true } else { false } }
    }

    func testWhileTheMacIsLockedTheStatusSaysNothingEither() async throws {
        let app = try lockable()
        let steps = await call(.steps(["key cmd+n"]))
        XCTAssertGreaterThan(steps.pictures, 0)
        try await eventually("they have them now, and Wisp keeps none") { pictures(app) == 0 }
        session.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        XCTAssertEqual(app.shortcut, .locked)
        let status = await call(.status)
        XCTAssertTrue(status.hasFailed)
        XCTAssertEqual(status.parts, [.text("The Mac is locked.")])
        session.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        let later = await call(.status)
        XCTAssertTrue(later.text.hasPrefix("The step is done."), later.text)
        XCTAssertEqual(later.pictures, 0, "Those were for the first one")
        app.door.turn(on: false)
        XCTAssertNil(app.door.current)
        await app.shutdown()
    }

    /// Nobody waits for the end of the steps, so the look that belongs to them is taken when somebody asks how it went.
    func testStepsThatNobodyWaitsForLeaveNoPictures() async throws {
        let app = try lockable(NotedHands(commandTime: .milliseconds(300)))
        let early = await call(.steps(["key cmd+n"]), patience: 0.05)
        XCTAssertTrue(early.text.hasPrefix("Wisp is still working on it."), early.text)
        XCTAssertEqual(early.pictures, 0)
        try await over(app)
        try await eventually("they are done") { app.door.current?.isOver ?? true }
        XCTAssertEqual(pictures(app), 0)
        let status = await call(.status)
        XCTAssertTrue(status.text.hasPrefix("The step is done.") && status.pictures > 0, status.text)
        let step = await call(.steps(["scroll e1 down 3"]))
        XCTAssertFalse(step.hasFailed, "The numbers in it count: \(step.text)")
        await app.shutdown()
    }

    // MARK: - Whoever lets go

    func testOnlyWhoeverWaitsForATaskCanEndItByLettingGo() async throws {
        let hands = NotedHands()
        hands.slows = { _ in .milliseconds(700) }
        let app = try openApp(hands, cues: NotedCues())
        let running = begin(.steps(["key cmd+n"]))
        try await eventually("it acts") { !hands.performed.isEmpty }
        for wish in [DoorWish.status, .look] {
            let number = client.call(wish, by: sender, patience: 20) { _ in }
            client.letGo(number)
        }
        let end = await running.value
        XCTAssertFalse(end.hasFailed, "Another helper of the same Claude Code has only asked how it goes: \(end.text)")
        await app.shutdown()
    }

    func testTheLastOneWhoWaitsEndsItByLettingGo() async throws {
        let hands = NotedHands()
        hands.slows = { _ in .seconds(20) }
        let app = try openApp(hands, cues: NotedCues())
        let early = await call(.steps(["key cmd+n"]), patience: 0.1)
        XCTAssertTrue(early.text.hasPrefix("Wisp is still working on it."), early.text)
        XCTAssertTrue(app.isActing, "It goes on")
        let number = client.call(.status, by: sender, patience: 20) { _ in XCTFail("Nobody waits for it") }
        client.letGo(number)
        try await eventually("it has stopped") { !app.isActing && app.phase == .idle }
        await app.shutdown()
    }

    // MARK: - The person begins something else

    /// "Esc Esc, no, do this instead": the keys go down while the step still lets go of what it held.
    func testAQuestionRightAfterEscapeIsNotThrownAway() async throws {
        for wish in [DoorWish.steps(["key cmd+n"]), .ask("Make a message")] {
            answer("On it.\n@do key cmd+n\n@do done \"There.\"")
            let hands = SlowToLetGo()
            hands.slows = { _ in .seconds(20) }
            let app = try openApp(hands, cues: NotedCues())
            let running = begin(wish)
            try await eventually("it acts") { !hands.performed.isEmpty }
            hands.watcher.onStop?(.escape)
            app.beginListening()
            XCTAssertTrue(app.isHeld)
            let end = await running.value
            XCTAssertTrue(end.hasFailed && end.text.contains("person"), end.text)
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertTrue(app.isHeld, "\(wish): they still talk")
            XCTAssertEqual(app.phase, .listening, "\(wish)")
            app.abandonListening()
            await app.shutdown()
        }
    }
}

/// Needs a moment to give back what it held.
private final class SlowToLetGo: NotedHands, @unchecked Sendable {
    override func end() { Thread.sleep(forTimeInterval: 0.15) }
}
