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
}
