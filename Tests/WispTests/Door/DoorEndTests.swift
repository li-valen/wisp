import AppKit
import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// How something for somebody at the door ends: who may end it, what they hear, and what is kept.
@MainActor
final class DoorEndTests: DoorAppCase {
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
